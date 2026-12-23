;;; A take's setup, loaded with --load (not shown): CIDER on the window's nREPL, the REPL kept
;;; behind, results laid out for reading. The form the cursor arrives
;;; at is made whole in the window.
;;; jank's nREPL has no print middleware, so *cider-result* gets one line: wider than the window,
;;; a map is broken to a key per line and a collection of maps to a map per line (layout only).

(setq cider-repl-pop-to-buffer-on-connect nil
      clojure-toplevel-inside-comment-form t
      undo-tree-auto-save-history nil)

(add-to-list 'display-buffer-alist
             '("\\*cider-result\\*" (display-buffer-reuse-window display-buffer-at-bottom)
               (window-height . 13)))

(defun det-video--sexp-width ()
  (save-excursion (let ((start (point))) (forward-sexp 1) (- (point) start))))

(defun det-video--break (indent width)
  (let ((map (eq (char-after) ?{))
        (count 0))
    (forward-char 1)
    (condition-case nil
        (while t
          (skip-chars-forward " ")
          (when (and (memq (char-after) '(?{ ?\[))
                     (> (det-video--sexp-width) (- width indent 1)))
            (save-excursion (det-video--break (+ indent 1) width)))
          (forward-sexp 1)
          (setq count (1+ count))
          (when (and (or (not map) (= 0 (% count 2)))
                     (looking-at ",? +"))
            (delete-region (point) (match-end 0))
            (insert "\n" (make-string (1+ indent) ?\s))))
      (error nil))))

(defun det-video--break-top (width)
  (goto-char (point-min))
  (skip-chars-forward " \t\n")
  (when (and (looking-at "[{[]") (> (det-video--sexp-width) width))
    (det-video--break 0 width)))

(defun det-video--layout ()
  (let ((buffer (get-buffer "*cider-result*")))
    (when buffer
      (with-current-buffer buffer
        (unless (eq (buffer-modified-tick) (and (boundp 'det-video--tick) det-video--tick))
          ;; A very long result (thousands of numbers) is left as it is: breaking it takes long.
          (when (< (buffer-size) 20000)
            (let ((inhibit-read-only t)
                  (width (max 40 (- (window-width (or (get-buffer-window buffer) (selected-window))) 4))))
              (save-excursion (det-video--break-top width))))
          (setq-local det-video--tick (buffer-modified-tick)))))))

;; A file shown during a take (opened with :e) starts at a place of it: the text in the file
;; <its path>.place, written by the take's script. Nothing typed to get there, nothing in the
;; echo area. (After the other hooks: one of them restores the place the file was last left at.)
(defun take--at-place (buffer)
  (when (buffer-live-p buffer)
    (with-current-buffer buffer
      (let ((place (concat buffer-file-name ".place")))
        (when (file-exists-p place)
          (let ((text (with-temp-buffer (insert-file-contents place) (string-trim (buffer-string))))
                (window (get-buffer-window buffer)))
            (goto-char (point-min))
            (when (search-forward text nil t)
              (beginning-of-line)
              (when window
                (set-window-point window (point))
                (with-selected-window window (recenter 1))))))))))

(defun take--place ()
  (when buffer-file-name
    (take--at-place (current-buffer))
    (run-at-time 0.15 nil #'take--at-place (current-buffer))))
(add-hook 'find-file-hook #'take--place 90)

;; The form the cursor arrives at (]] or [[) shown whole when it fits, not cut by the window's end.
(defun take--show-form ()
  (when (and buffer-file-name (string-suffix-p ".jank" buffer-file-name)
             (bolp) (looking-at "\\s(")
             (not (eq (point) (and (boundp 'take--shown) take--shown))))
    (setq-local take--shown (point))
    (ignore-errors
      (let ((end (save-excursion (forward-sexp 1) (point))))
        (unless (pos-visible-in-window-p end)
          (recenter 2))))))
(add-hook 'post-command-hook #'take--show-form)

(run-with-timer 0.5 0.2 #'det-video--layout)
(run-at-time 3 nil (lambda () (cider-connect-clj '(:host "localhost" :port %PORT%))))
