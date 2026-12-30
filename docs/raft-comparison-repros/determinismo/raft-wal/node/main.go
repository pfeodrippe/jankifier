// SPDX-License-Identifier: MIT
//
// raft-wal-node: the real github.com/hashicorp/raft-wal on this node's disk, behind a line of JSON
// per request. Every entry's data describes itself (its batch, its place in it, a CRC), so an
// entry the log returns that nobody wrote whole says so.
package main

import (
	"bufio"
	"bytes"
	"encoding/binary"
	"encoding/json"
	"flag"
	"fmt"
	"hash/crc32"
	"net"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/hashicorp/go-hclog"
	"github.com/hashicorp/raft"
	wal "github.com/hashicorp/raft-wal"
)

const (
	fileHeaderLen  = 32
	frameHeaderLen = 8
	frameEntry     = 1
	frameIndex     = 2
	frameCommit    = 3
	dataHeaderLen  = 24 // batch (8), index (8), position (2), count (2), crc (4)
)

type request struct {
	Op    string `json:"op"`
	Batch uint64 `json:"batch"`
	// Encoded length of each entry (raft-wal's frame length), a multiple of 8.
	Lens []int `json:"lens"`
}

type reply struct {
	Ok      bool     `json:"ok"`
	Err     string   `json:"err,omitempty"`
	Sealed  bool     `json:"sealed"`
	First   uint64   `json:"first"`
	Last    uint64   `json:"last"`
	Corrupt []uint64 `json:"corrupt"` // entries whose data fails its own CRC, or does not decode
	Partial []uint64 `json:"partial"` // entries of a batch that is not all there
	Batches []uint64 `json:"batches"` // the batches in the log, in order
	Stale   []int    `json:"stale"`   // lengths of the entry frames on disk past the log's end
	Room    int      `json:"room"`    // bytes left in the tail's segment
}

type node struct {
	mu          sync.Mutex
	dir         string
	segmentSize int
	wal         *wal.WAL
	openErr     error
	epoch       time.Time
}

func (n *node) open() {
	n.wal, n.openErr = wal.Open(n.dir, wal.WithSegmentSize(n.segmentSize),
		wal.WithLogger(hclog.New(&hclog.LoggerOptions{Name: "wal", Output: os.Stderr})))
	if n.openErr != nil {
		fmt.Fprintf(os.Stderr, "open: %v\n", n.openErr)
	}
}

func encodedLen(l *raft.Log) int {
	var buffer bytes.Buffer
	if err := (&wal.BinaryCodec{}).Encode(l, &buffer); err != nil {
		panic(err)
	}
	return buffer.Len()
}

func (n *node) entry(batch, index uint64, position, count, want int) *raft.Log {
	l := &raft.Log{Index: index, Term: 1, Type: raft.LogCommand, AppendedAt: n.epoch}
	size := want
	for { // The data's length prefix is a varint: settle on the size that encodes to `want`.
		l.Data = make([]byte, max(size, dataHeaderLen))
		over := encodedLen(l) - want
		if over <= 0 || size <= dataHeaderLen {
			break
		}
		size -= over
	}
	binary.LittleEndian.PutUint64(l.Data[0:], batch)
	binary.LittleEndian.PutUint64(l.Data[8:], index)
	binary.LittleEndian.PutUint16(l.Data[16:], uint16(position))
	binary.LittleEndian.PutUint16(l.Data[18:], uint16(count))
	for i := dataHeaderLen; i < len(l.Data); i++ {
		l.Data[i] = byte(batch>>(8*(uint(i)%8))) | 0x80 // Never zeros: a lost page shows.
	}
	binary.LittleEndian.PutUint32(l.Data[20:], dataCRC(l.Data))
	return l
}

func dataCRC(data []byte) uint32 {
	sum := crc32.NewIEEE()
	sum.Write(data[:20])
	sum.Write(data[dataHeaderLen:])
	return sum.Sum32()
}

func (n *node) handle(q *request) (r reply) {
	n.mu.Lock()
	defer n.mu.Unlock()
	defer func() {
		if p := recover(); p != nil {
			r.Ok, r.Err = false, fmt.Sprintf("panic: %v", p)
		}
	}()
	if n.openErr != nil {
		return reply{Err: "open: " + n.openErr.Error()}
	}
	first, err := n.wal.FirstIndex()
	if err != nil {
		return reply{Err: err.Error()}
	}
	last, err := n.wal.LastIndex()
	if err != nil {
		return reply{Err: err.Error()}
	}
	switch q.Op {
	case "append":
		logs := make([]*raft.Log, len(q.Lens))
		for i, want := range q.Lens {
			logs[i] = n.entry(q.Batch, last+1+uint64(i), i, len(q.Lens), want)
		}
		if err := n.wal.StoreLogs(logs); err != nil {
			return reply{Err: err.Error(), Sealed: strings.Contains(err.Error(), "sealed")}
		}
		return reply{Ok: true, First: first, Last: last + uint64(len(logs))}
	case "check":
		r = reply{Ok: true, First: first, Last: last}
		n.check(&r)
		r.Stale, r.Room = n.stale(last)
		return r
	}
	return reply{Err: "unknown op"}
}

type place struct {
	index           uint64
	batch           uint64
	position, count int
}

func (n *node) check(r *reply) {
	if r.Last == 0 {
		return
	}
	var run []place
	flush := func() {
		if len(run) == 0 {
			return
		}
		r.Batches = append(r.Batches, run[0].batch)
		if len(run) != run[0].count {
			for _, p := range run {
				r.Partial = append(r.Partial, p.index)
			}
		}
		run = nil
	}
	for index := r.First; index <= r.Last; index++ {
		var l raft.Log
		err := n.wal.GetLog(index, &l)
		if err != nil || l.Index != index || len(l.Data) < dataHeaderLen ||
			binary.LittleEndian.Uint32(l.Data[20:]) != dataCRC(l.Data) {
			fmt.Fprintf(os.Stderr, "entry %d is corrupt: err=%v index=%d size=%d\n", index, err, l.Index, len(l.Data))
			r.Corrupt = append(r.Corrupt, index)
			flush()
			continue
		}
		p := place{index, binary.LittleEndian.Uint64(l.Data), int(binary.LittleEndian.Uint16(l.Data[16:])), int(binary.LittleEndian.Uint16(l.Data[18:]))}
		if len(run) > 0 && (run[0].batch != p.batch || p.position != len(run)) {
			flush()
		}
		run = append(run, p)
	}
	flush()
}

// stale: the entry frames in the newest segment file past the log's last entry, as
// segment/reader.go walks them: what an earlier crash left on the disk.
func (n *node) stale(last uint64) ([]int, int) {
	files, _ := filepath.Glob(filepath.Join(n.dir, "*.wal"))
	if len(files) == 0 {
		return nil, 0
	}
	sort.Strings(files)
	data, err := os.ReadFile(files[len(files)-1])
	if err != nil || len(data) < fileHeaderLen {
		return nil, 0
	}
	base := binary.LittleEndian.Uint64(data[8:])
	live := 0
	if last >= base {
		live = int(last - base + 1)
	}
	var stale []int
	seen, end := 0, fileHeaderLen
	for offset := fileHeaderLen; offset+frameHeaderLen <= len(data); {
		kind, length := data[offset], int(binary.LittleEndian.Uint32(data[offset+4:]))
		if kind < frameEntry || kind > frameCommit {
			break
		}
		if kind == frameEntry {
			if seen++; seen > live {
				stale = append(stale, length)
			}
		}
		offset += frameHeaderLen
		if kind != frameCommit {
			offset += (length + 7) &^ 7
		}
		if seen <= live {
			end = offset
		}
	}
	return stale, n.segmentSize - end
}

func main() {
	dir := flag.String("dir", "/var/lib/raft-wal", "")
	size := flag.Int("segment-size", 256*1024, "")
	flag.Parse()
	if err := os.MkdirAll(*dir, 0o755); err != nil {
		panic(err)
	}
	n := &node{dir: *dir, segmentSize: *size, epoch: time.Unix(1700000000, 0).UTC()}
	n.open()
	listener, err := net.Listen("tcp", ":8400")
	if err != nil {
		panic(err)
	}
	for {
		connection, err := listener.Accept()
		if err != nil {
			continue
		}
		go func() {
			defer connection.Close()
			reader := bufio.NewReader(connection)
			for {
				line, err := reader.ReadBytes('\n')
				if err != nil {
					return
				}
				var q request
				if err := json.Unmarshal(line, &q); err != nil {
					return
				}
				out, _ := json.Marshal(n.handle(&q))
				if _, err := connection.Write(append(out, '\n')); err != nil {
					return
				}
			}
		}()
	}
}
