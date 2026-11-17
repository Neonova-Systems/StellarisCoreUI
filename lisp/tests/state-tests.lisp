;;;; state-tests.lisp --- characterization tests for the pure state layer.
;;;;
;;;; Every expected value here is a literal written down independently of the
;;;; implementation, so a change in behaviour shows up as a failure rather
;;;; than as a matching recomputation.

(in-package #:ags-tests)

(load (merge-pathnames "../state.lisp"
                       (make-pathname :name nil :type nil :version nil
                                      :defaults *load-truename*)))

;;; ── JSON reader and writer ──────────────────────────────────────────────────

(let ((table (json-read-string "{\"alpha\": \"beta\"}")))
  (assert-true (hash-table-p table) "a JSON object reads as a hash table")
  (assert-equal 1 (hash-table-count table) "the object has one key")
  (assert-equal "beta" (gethash "alpha" table) "the string value is read"))

(let ((table (make-hash-table :test #'equal)))
  (setf (gethash "alpha" table) "beta")
  (assert-equal "{
  \"alpha\": \"beta\"
}" (json-write-string table) "a flat object is written with two-space indent"))

(let* ((table (make-hash-table :test #'equal)))
  (setf (gethash "alpha" table) "beta")
  (let ((round-tripped (json-read-string (json-write-string table))))
    (assert-equal "beta" (gethash "alpha" round-tripped)
                  "a flat object survives a write/read round trip")))

(assert-equal '(1 2 3) (json-read-string "[1, 2, 3]")
              "a JSON array reads as a list of numbers")
(assert-equal "[\"a\", \"b\"]" (json-write-string '("a" "b"))
              "a list of strings is written as a JSON array")
(assert-equal '("a" "b") (json-read-string (json-write-string '("a" "b")))
              "an array survives a write/read round trip")

(assert-equal t (json-read-string "true") "true reads as T")
(assert-equal nil (json-read-string "false") "false reads as NIL")
(assert-equal "true" (json-write-string t) "T writes as true")
(assert-equal "false" (json-write-string nil) "NIL writes as false")
(assert-equal t (json-read-string (json-write-string t))
              "a boolean survives a write/read round trip")

(let ((table (json-read-string "{\"visible\": true}")))
  (assert-equal t (gethash "visible" table) "a boolean object value is read"))

;;; ── rolling windows ─────────────────────────────────────────────────────────

(assert-equal '(1 2 3) (coerce (update-rolling-window #(1 2) 3 5) 'list)
              "a new point is appended")
(assert-equal '(2 3 4) (coerce (update-rolling-window #(1 2 3) 4 3) 'list)
              "the oldest point is dropped at the cap")
(assert-equal '(5) (coerce (update-rolling-window #() 5 4) 'list)
              "an empty window takes the first point")
(assert-equal '(3) (coerce (update-rolling-window #(1 2) 3 1) 'list)
              "a window of one keeps only the newest point")

;;; ── array reorder ───────────────────────────────────────────────────────────

(assert-equal '("c" "a" "b") (move-to-first '("a" "b" "c") "c")
              "move-to-first moves a present item to the front")
(assert-equal '("a" "b" "c") (move-to-first '("a" "b" "c") "z")
              "move-to-first leaves an absent item alone")
(assert-equal '("a" "b" "c") (move-to-first '("a" "b" "c") "a")
              "move-to-first leaves an item already at the front alone")
(assert-equal '((:id 3) (:id 1) (:id 2))
              (move-to-first '((:id 1) (:id 2) (:id 3)) 3
                             :key (lambda (item) (getf item :id)))
              "move-to-first honours a key function")

(assert-equal '("b" "c" "a") (move-to-last '("a" "b" "c") "a")
              "move-to-last moves a present item to the end")
(assert-equal '("a" "b" "c") (move-to-last '("a" "b" "c") "z")
              "move-to-last leaves an absent item alone")
(assert-equal '("a" "b" "c") (move-to-last '("a" "b" "c") "c")
              "move-to-last leaves an item already at the end alone")

;;; ── formatting ──────────────────────────────────────────────────────────────

(assert-equal "0 Bytes" (format-bytes 0) "zero bytes has no unit scaling")
(assert-equal "1.00 KB" (format-bytes 1024) "1024 bytes is one kilobyte")
(assert-equal "1.50 KB" (format-bytes 1536) "1536 bytes is one and a half kilobytes")

;;; ── colours ─────────────────────────────────────────────────────────────────

(assert-equal '(1.0d0 0.5019607843137255d0 0.0d0 1.0d0)
              (multiple-value-list (hex-to-rgba "#ff8000"))
              "a leading hash is accepted and channels are scaled to 0..1")
(assert-equal '(0.0d0 1.0d0 0.0d0 1.0d0)
              (multiple-value-list (hex-to-rgba "00FF00"))
              "a hex string without a hash is accepted")
(assert-equal '(0.0d0 0.0d0 0.0d0 1.0d0)
              (multiple-value-list (hex-to-rgba "#000000" :alpha 2.0d0))
              "alpha above one is clamped to one")
(assert-equal '(0.0d0 0.0d0 0.0d0 0.0d0)
              (multiple-value-list (hex-to-rgba "#000000" :alpha -0.5d0))
              "alpha below zero is clamped to zero")

;;; ── random names ────────────────────────────────────────────────────────────

(assert-equal 24 (length (create-random-string 24))
              "the requested length is honoured")
(assert-equal "" (create-random-string 0) "a zero length is empty")
(assert-true
 (every (lambda (character)
          (find character
                "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"
                :test #'char=))
        (create-random-string 64))
 "every character comes from the alphanumeric charset")

;;; ── request names ───────────────────────────────────────────────────────────

(assert-equal "DataStream" (state-request-name "dataStreamVisible")
              "a known cache key maps to its request name")
(assert-equal "MusicPlayer" (state-request-name "musicPlayerVisible")
              "the music player key maps to its request name")
(assert-equal nil (state-request-name "notAKey")
              "an unknown cache key has no request name")

;;; ── pure JSON helpers ───────────────────────────────────────────────────────

(assert-equal 2 (json-skip-whitespace "  x" 0)
              "leading spaces are skipped")
(assert-equal 4 (json-skip-whitespace (coerce (list #\Space #\Tab #\Newline #\Return #\x) 'string) 0)
              "every JSON whitespace character is skipped")
(assert-equal 0 (json-skip-whitespace "abc" 0)
              "a non-space position is left alone")

(assert-equal "a\\\"b\\\\c\\n\\t\\r"
              (json-escape (coerce (list #\a #\" #\b #\\ #\c #\Newline #\Tab #\Return) 'string))
              "quote, backslash, newline, tab and return are escaped")

(assert-equal '("abc" 5) (multiple-value-list
                          (json-parse-string "\"abc\" rest" 0))
              "a string token returns its text and the next position")
(assert-equal '(t 4) (multiple-value-list (json-parse-atom "true," 0))
              "the true atom reads as T")
(assert-equal '(nil 5) (multiple-value-list (json-parse-atom "false]" 0))
              "the false atom reads as NIL")
(assert-equal '(42 2) (multiple-value-list (json-parse-atom "42 " 0))
              "a numeric atom reads as a number")

;;; ── state lookup ────────────────────────────────────────────────────────────

(let ((*global-state* (make-hash-table :test #'equal)))
  (setf (gethash "present" *global-state*) t)
  (assert-equal t (state-value "present")
                "a bound state table answers without touching the cache")
  (assert-equal nil (state-value "absent")
                "an absent key reads as NIL"))

;;; ── guards at the shell boundary ────────────────────────────────────────────

(assert-signals (run-command-raw 42)
                "run-command-raw rejects a non-string command" type-error)
(assert-signals (run-command 42)
                "run-command rejects a non-string command" type-error)
(assert-signals (run-command-async 42 (lambda (output) output))
                "run-command-async rejects a non-string command" type-error)
(assert-signals (run-command-async "true" 42)
                "run-command-async rejects a non-function callback" type-error)
(assert-signals (add-timeout "100" (lambda () nil))
                "add-timeout rejects a non-integer delay" type-error)
(assert-signals (add-timeout 100 42)
                "add-timeout rejects a non-function callback" type-error)
(assert-signals (add-repeating-timeout "100" (lambda () nil))
                "add-repeating-timeout rejects a non-integer delay" type-error)
(assert-signals (add-repeating-timeout 100 42)
                "add-repeating-timeout rejects a non-function callback" type-error)
(assert-signals (make-trampoline 42)
                "make-trampoline rejects a non-function callback" type-error)

(assert-true (stringp (run-command-raw "true"))
             "a string command still returns output")
(assert-true (stringp (run-command "true"))
             "run-command still returns output")
;; RUN-COMMAND-ASYNC, ADD-TIMEOUT and ADD-REPEATING-TIMEOUT need a live GLib
;; main loop (g_timeout_add_full is not resolvable here), so only their guard
;; path is exercised; a valid call would fail on the missing typelib, not on
;; the argument check.
(assert-true (not (null (make-trampoline (lambda () nil))))
             "a valid function still gets a trampoline")

;;; ── guards at the JSON/state boundary ───────────────────────────────────────

(assert-signals (json-read-string 42)
                "json-read-string rejects non-string text" type-error)
(assert-signals (read-json 42 nil)
                "read-json rejects a non-string file name" type-error)
(assert-signals (write-json 42 t)
                "write-json rejects a non-string file name" type-error)
(assert-signals (cache-path 42)
                "cache-path rejects a non-string file name" type-error)

(assert-equal t (json-read-string "true")
              "a string argument still parses")
(assert-true (stringp (json-write-string '("a")))
             "json-write-string still returns a string")
(assert-true (pathnamep (cache-path "guard-test.json"))
             "a string file name still yields a pathname")
