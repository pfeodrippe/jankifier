;; SPDX-License-Identifier: MIT
(ns raft-bin
  "Pure Clojure encoder/decoder for jankifier's `raft.bin` framed binary protocol
  (4-byte big-endian length + 'RAFT' magic + version + payload length + header checksum +
  payload + payload checksum, each a CRC32 made odd). Shared by Raft and DB Determinismo workloads."
  (:import (java.io ByteArrayOutputStream DataInputStream DataOutputStream EOFException)
           (java.net InetSocketAddress Socket)
           (java.nio.charset StandardCharsets)
           (java.util.zip CRC32)))

(set! *warn-on-reflection* true)

(def magic 0x52414654) ;; "RAFT"
;; What `raft.bin/version` says: 5 where the payload has 128 zeros in a row, which only files need.
(def versions #{4 5})
(def head-size 13) ;; 4 magic + 1 ver + 4 len + 4 header-crc
(def crc-size 4)

(defn- checksum ^long [^bytes bs ^long off ^long len]
  (let [c (CRC32.)]
    (.update c bs (int off) (int len))
    (bit-or 1 (.getValue c))))

(defn- write-sized! [^DataOutputStream out ^long tag ^String s]
  (let [bs (.getBytes s StandardCharsets/UTF_8)]
    (.writeByte out (int tag))
    (.writeInt out (alength bs))
    (.write out bs)))

(defn- write-val! [^DataOutputStream out v]
  (cond
    (nil? v) (.writeByte out 0)
    (false? v) (.writeByte out 1)
    (true? v) (.writeByte out 2)
    (integer? v) (do (.writeByte out 3)
                     (.writeLong out (long v)))
    (keyword? v) (write-sized! out 4 (if-let [ns-part (namespace v)]
                                       (str ns-part "/" (name v))
                                       (name v)))
    (string? v) (write-sized! out 5 v)
    (sequential? v) (let [items (vec v)]
                      (.writeByte out 6)
                      (.writeInt out (count items))
                      (doseq [x items] (write-val! out x)))
    (map? v) (do (.writeByte out 7)
                 (.writeInt out (* 2 (count v)))
                 (doseq [[k val] v]
                   (write-val! out k)
                   (write-val! out val)))
    :else (throw (ex-info (str "raft-bin: unsupported value type " (type v)) {:value v}))))

(defn encode-frame
  "Encode Clojure value `v` into a length-prefixed `raft.bin` wire byte array."
  ^bytes [v]
  (let [payload-baos (ByteArrayOutputStream. 256)
        payload-dos (DataOutputStream. payload-baos)]
    (write-val! payload-dos v)
    (.flush payload-dos)
    (let [payload (.toByteArray payload-baos)
          plen (alength payload)
          head-baos (ByteArrayOutputStream. 16)
          head-dos (DataOutputStream. head-baos)]
      (.writeInt head-dos (int magic))
      (.writeByte head-dos 4)
      (.writeInt head-dos plen)
      (.flush head-dos)
      (let [head9 (.toByteArray head-baos)
            hcrc (checksum head9 0 9)
            pcrc (checksum payload 0 plen)
            frame-len (+ head-size plen crc-size)
            out-baos (ByteArrayOutputStream. (+ 4 frame-len))
            out-dos (DataOutputStream. out-baos)]
        (.writeInt out-dos (int frame-len))
        (.write out-dos head9)
        (.writeInt out-dos (unchecked-int hcrc))
        (.write out-dos payload)
        (.writeInt out-dos (unchecked-int pcrc))
        (.flush out-dos)
        (.toByteArray out-baos)))))

(defn- read-u32 ^long [^bytes bs ^long off]
  (bit-or (bit-shift-left (bit-and (long (aget bs (int off))) 0xff) 24)
          (bit-shift-left (bit-and (long (aget bs (int (+ off 1)))) 0xff) 16)
          (bit-shift-left (bit-and (long (aget bs (int (+ off 2)))) 0xff) 8)
          (bit-and (long (aget bs (int (+ off 3)))) 0xff)))

(defn- read-i64 ^long [^bytes bs ^long off]
  (loop [i 0 acc 0]
    (if (= i 8)
      acc
      (recur (inc i)
             (bit-or (bit-shift-left acc 8)
                     (bit-and (long (aget bs (int (+ off i)))) 0xff))))))

(defn- read-val [^bytes bs ^long off ^long end ^long depth]
  (when (or (> depth 12) (>= off end))
    (throw (ex-info "raft-bin: truncated or too deep" {:off off :end end :depth depth})))
  (let [tag (bit-and (long (aget bs (int off))) 0xff)
        pos (inc off)]
    (case tag
      0 [nil pos]
      1 [false pos]
      2 [true pos]
      3 (do (when (> (+ pos 8) end) (throw (ex-info "raft-bin: short int" {})))
            [(read-i64 bs pos) (+ pos 8)])
      4 (do (when (> (+ pos 4) end) (throw (ex-info "raft-bin: short kw len" {})))
            (let [n (read-u32 bs pos)
                  spos (+ pos 4)]
              (when (> (+ spos n) end) (throw (ex-info "raft-bin: short kw" {})))
              [(keyword (String. bs (int spos) (int n) StandardCharsets/UTF_8)) (+ spos n)]))
      5 (do (when (> (+ pos 4) end) (throw (ex-info "raft-bin: short str len" {})))
            (let [n (read-u32 bs pos)
                  spos (+ pos 4)]
              (when (> (+ spos n) end) (throw (ex-info "raft-bin: short str" {})))
              [(String. bs (int spos) (int n) StandardCharsets/UTF_8) (+ spos n)]))
      6 (do (when (> (+ pos 4) end) (throw (ex-info "raft-bin: short vec len" {})))
            (let [n (read-u32 bs pos)]
              (loop [i 0 cur (+ pos 4) acc (transient [])]
                (if (= i n)
                  [(persistent! acc) cur]
                  (let [[v nxt] (read-val bs cur end (inc depth))]
                    (recur (inc i) (long nxt) (conj! acc v)))))))
      7 (do (when (> (+ pos 4) end) (throw (ex-info "raft-bin: short map len" {})))
            (let [n (read-u32 bs pos)]
              (when (odd? n) (throw (ex-info "raft-bin: odd map count" {:n n})))
              (loop [i 0 cur (+ pos 4) acc (transient {})]
                (if (= i n)
                  [(persistent! acc) cur]
                  (let [[k nxt1] (read-val bs cur end (inc depth))
                        [v nxt2] (read-val bs (long nxt1) end (inc depth))]
                    (recur (+ i 2) (long nxt2) (assoc! acc k v)))))))
      (throw (ex-info (str "raft-bin: bad tag " tag) {:tag tag})))))

(defn decode-frame
  "Decode a `raft.bin` frame (bytes AFTER the 4-byte length prefix). Returns the
  decoded Clojure value or throws on bad magic/version/length/CRC."
  [^bytes frame]
  (let [flen (alength frame)]
    (when (< flen (+ head-size crc-size))
      (throw (ex-info "raft-bin: short frame" {:len flen})))
    (let [m (read-u32 frame 0)
          ver (bit-and (long (aget frame 4)) 0xff)
          plen (read-u32 frame 5)
          hcrc (read-u32 frame 9)]
      (when (or (not= m magic) (not (versions ver)))
        (throw (ex-info "raft-bin: bad header" {:magic m :version ver})))
      (when (not= (+ head-size plen crc-size) flen)
        (throw (ex-info "raft-bin: length mismatch" {:plen plen :flen flen})))
      (when (not= hcrc (checksum frame 0 9))
        (throw (ex-info "raft-bin: header crc mismatch" {})))
      (let [pcrc (read-u32 frame (+ head-size plen))]
        (when (not= pcrc (checksum frame head-size plen))
          (throw (ex-info "raft-bin: payload crc mismatch" {})))
        (let [[v end-pos] (read-val frame head-size (+ head-size plen) 0)]
          (when (not= end-pos (+ head-size plen))
            (throw (ex-info "raft-bin: trailing payload bytes" {:end end-pos})))
          v)))))

(defn rpc-call-once
  "Open a fresh TCP connection to `host:port`, send one `raft.bin` frame, read one reply frame.
  Returns `{:status :reply :value v}`, `{:status :unsent}`, `{:status :unknown}`, or `{:status :bad-frame :size n}`."
  [^String host port req timeout-ms max-frame-bytes]
  (let [port (long port)
        timeout-ms (long timeout-ms)
        max-frame-bytes (long max-frame-bytes)
        wire (encode-frame req)
        sock (Socket.)]
    (try
      (try
        (.connect sock (InetSocketAddress. host (int port)) (int timeout-ms))
        (.setSoTimeout sock (int timeout-ms))
        (.setTcpNoDelay sock true)
        (catch Throwable _
          (throw (ex-info "connect-failed" {::unsent true}))))
      (let [out (.getOutputStream sock)
            in (DataInputStream. (.getInputStream sock))]
        (.write out wire)
        (.flush out)
        (let [sz (bit-and (long (.readInt in)) 0xffffffff)]
          (if (or (<= sz 0) (> sz max-frame-bytes))
            {:status :bad-frame :size sz}
            (let [buf (byte-array (int sz))]
              (.readFully in buf)
              (try
                {:status :reply :value (decode-frame buf) :size sz}
                (catch Throwable _
                  {:status :bad-frame :size sz}))))))
      (catch clojure.lang.ExceptionInfo e
        (if (::unsent (ex-data e))
          {:status :unsent}
          {:status :unknown}))
      (catch InterruptedException e
        (.interrupt (Thread/currentThread))
        (throw e))
      (catch EOFException _
        {:status :unknown})
      (catch Throwable _
        {:status :unknown})
      (finally
        (try (.close sock) (catch Throwable _ nil))))))
