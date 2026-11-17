;;;; state.lisp --- the persistent state and cache layer for the Lisp cards.
;;;;
;;;; Ports helper/constants.ts, helper/json.ts, helper/array-reorder.ts,
;;;; helper/dashboard-cards.ts and the state half of helper/behaviour.ts.
;;;;
;;;; A card window loads support.lisp, then this file.

(load (merge-pathnames "support.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gotk "Gtk" "4.0")
  (gio "Gio" "2.0")
  (glib "GLib" "2.0"))

;;;; --- paths --------------------------------------------------------------

(defparameter *home-dir* (user-homedir-pathname)
  "The user's home directory.")

(defparameter *icon-dir*
  (namestring (merge-pathnames ".config/ags/assets/icon/" *home-dir*))
  "The icon asset directory.")

(defparameter *cache-dir*
  (namestring (merge-pathnames ".cache/ags/" *home-dir*))
  "The AGS cache directory. Files here outlive a process.")

(defparameter *wallpaper-json* "wallpaper.json")
(defparameter *signal-json* "signal.json")
(defparameter *global-state-json* "global-state.json")
(defparameter *dashboard-visible-workspace-json* "visible-on-workspace.json")
(defparameter *dashboard-cards-order-json* "dashboard-cards-order.json")
(defparameter *tooltip-context-menu* "Right click to open context menu")

;;;; --- JSON ---------------------------------------------------------------
;;;
;;; No JSON library is installed, and the state files are flat objects, arrays
;;; of strings, and booleans. That is all this reader and writer handle: an
;;; object is a hash table with string keys, an array is a list, and the
;;; scalars are strings, numbers, t and nil.

(declaim (ftype (function (string integer) (values t integer))
                json-parse-value))
(declaim (ftype (function (string integer) (values hash-table integer))
                json-parse-object))
(declaim (ftype (function (string integer) (values list integer))
                json-parse-array))
;; A JSON atom is T, NIL, a number or an unparsed token string, so T is the
;; honest value type; the position is always an integer.
(declaim (ftype (function (string integer) (values t integer))
                json-parse-atom))

(defun json-skip-whitespace (text position)
  (loop while (and (< position (length text))
                   (member (char text position)
                           '(#\Space #\Tab #\Newline #\Return)))
        do (incf position))
  position)

(defun json-parse-string (text position)
  "Read a JSON string at POSITION. Returns (value . next-position)."
  (assert (char= (char text position) #\"))
  (let ((pieces (make-array 0 :adjustable t :fill-pointer 0))
        (index (1+ position)))
    (loop
      (let ((character (char text index)))
        (cond
          ((char= character #\")
           (return (values (coerce pieces 'string) (1+ index))))
          ((char= character #\\)
           (let ((escaped (char text (1+ index))))
             (vector-push-extend
              (case escaped
                (#\n #\Newline) (#\t #\Tab) (#\r #\Return)
                (#\b #\Backspace) (#\f #\Page)
                (otherwise escaped))
              pieces)
             (incf index 2)))
          (t
           (vector-push-extend character pieces)
           (incf index)))))))

(defun json-parse-value (text position)
  (let ((position (json-skip-whitespace text position)))
    (case (char text position)
      (#\{ (json-parse-object text position))
      (#\[ (json-parse-array text position))
      (#\" (json-parse-string text position))
      (otherwise (json-parse-atom text position)))))

(defun json-parse-atom (text position)
  (let* ((start position)
         (end (or (position-if (lambda (character)
                                 (member character '(#\, #\} #\] #\Space
                                                     #\Tab #\Newline #\Return)))
                               text :start start)
                  (length text)))
         (token (subseq text start end)))
    (values (cond ((string= token "true") t)
                  ((string= token "false") nil)
                  ((string= token "null") nil)
                  ((every (lambda (character)
                            (or (digit-char-p character)
                                (member character '(#\- #\+ #\. #\e #\E))))
                          token)
                   (or (ignore-errors (read-from-string token)) token))
                  (t token))
            end)))

(defun json-parse-object (text position)
  "Read a JSON object into a hash table with string keys."
  (let ((table (make-hash-table :test #'equal))
        (index (1+ position)))
    (loop
      (setf index (json-skip-whitespace text index))
      (when (char= (char text index) #\})
        (return (values table (1+ index))))
      (when (char= (char text index) #\,)
        (incf index)
        (setf index (json-skip-whitespace text index)))
      (multiple-value-bind (key next) (json-parse-string text index)
        (setf index (json-skip-whitespace text next))
        (assert (char= (char text index) #\:))
        (setf index (json-skip-whitespace text (1+ index)))
        (multiple-value-bind (value after) (json-parse-value text index)
          (setf (gethash key table) value)
          (setf index after))))))

(defun json-parse-array (text position)
  "Read a JSON array into a list."
  (let ((items '())
        (index (1+ position)))
    (loop
      (setf index (json-skip-whitespace text index))
      (when (char= (char text index) #\])
        (return (values (nreverse items) (1+ index))))
      (when (char= (char text index) #\,)
        (incf index)
        (setf index (json-skip-whitespace text index)))
      (multiple-value-bind (value after) (json-parse-value text index)
        (push value items)
        (setf index after)))))

(defun json-read-string (text)
  "Parse TEXT as JSON and return the value."
  (check-type text string "JSON text")
  (multiple-value-bind (value position) (json-parse-value text 0)
    (declare (ignore position))
    value))

(defun json-escape (string)
  (with-output-to-string (stream)
    (loop for character across string
          do (case character
               (#\" (write-string "\\\"" stream))
               (#\\ (write-string "\\\\" stream))
               (#\Newline (write-string "\\n" stream))
               (#\Return (write-string "\\r" stream))
               (#\Tab (write-string "\\t" stream))
               (otherwise (write-char character stream))))))

(defun json-write-value (value stream indent)
  (let ((padding (make-string indent :initial-element #\Space)))
    (cond
      ((hash-table-p value)
       (write-char #\{ stream)
       (write-char #\Newline stream)
       (let ((first t))
         (maphash
          (lambda (key item)
            (unless first (write-char #\, stream) (write-char #\Newline stream))
            (setf first nil)
            (write-string padding stream)
            (write-string "  " stream)
            (write-char #\" stream)
            (write-string (json-escape key) stream)
            (write-string "\": " stream)
            (json-write-value item stream (+ indent 2)))
          value))
       (write-char #\Newline stream)
       (write-string padding stream)
       (write-char #\} stream))
      ((and (listp value) value)
       (write-char #\[ stream)
       (loop for (item . rest) on value
             do (json-write-value item stream indent)
                (when rest (write-string ", " stream)))
       (write-char #\] stream))
      ((stringp value)
       (write-char #\" stream)
       (write-string (json-escape value) stream)
       (write-char #\" stream))
      ((eq value t) (write-string "true" stream))
      ((null value) (write-string "false" stream))
      ((numberp value) (format stream "~a" value))
      (t (write-char #\" stream)
         (write-string (json-escape (princ-to-string value)) stream)
         (write-char #\" stream)))))

(declaim (ftype (function (t) string) json-write-string))

(defun json-write-string (value)
  (with-output-to-string (stream)
    (json-write-value value stream 0)))

;;;; --- reading and writing JSON files -------------------------------------

(defun read-file-text (pathname)
  (handler-case
      (uiop:read-file-string pathname)
    (error () nil)))

(defun write-file-text (pathname text)
  (ensure-directories-exist pathname)
  (with-open-file (stream pathname :direction :output
                                  :if-exists :supersede
                                  :if-does-not-exist :create
                                  :external-format :utf-8)
    (write-string text stream)))

(defun read-json (file-name default-value)
  "Read FILE-NAME from the cache directory, or return DEFAULT-VALUE.

A missing or unreadable file is written back with the default, like the TSX."
  (check-type file-name string "a cache file name")
  (let ((pathname (merge-pathnames file-name *cache-dir*)))
    (let ((text (read-file-text pathname)))
      (if (and text (plusp (length (string-trim '(#\Space #\Newline) text))))
          (or (handler-case (json-read-string text)
                (error (condition)
                  (format t "Failed to parse ~a: ~a~%" pathname condition)
                  (write-file-text pathname (json-write-string default-value))
                  default-value))
              default-value)
          (progn
            (write-file-text pathname (json-write-string default-value))
            default-value)))))

(defun write-json (file-name value)
  "Write VALUE as JSON to FILE-NAME in the cache directory."
  (check-type file-name string "a cache file name")
  (write-file-text (merge-pathnames file-name *cache-dir*)
                   (json-write-string value)))

;;;; --- cache helpers ------------------------------------------------------

(defun cache-path (file-name)
  (check-type file-name string "a cache file name")
  (merge-pathnames file-name *cache-dir*))

(defun monitor-cache-file (file-name callback &key (interval-ms 500))
  "Call CALLBACK when FILE-NAME in the cache directory changes.

The modification time is polled, which needs no GFile: g_file_new_for_path is
a namespace function that the binding does not expose as a class constructor."
  (let ((path (cache-path file-name))
        (last nil))
    (setf last (ignore-errors (file-write-date path)))
    (add-repeating-timeout
     interval-ms
     (lambda ()
       (let ((now (ignore-errors (file-write-date path))))
         (unless (eql now last)
           (setf last now)
           (when now (funcall callback))))))))

;;;; --- global state -------------------------------------------------------

(defparameter *state-keys*
  '(("dataStreamVisible" . "DataStream")
    ("systemInfoVisible" . "SystemInfo")
    ("networkInfoVisible" . "NetworkInfo")
    ("filesystemInfoVisible" . "FilesystemInfo")
    ("hardwareInfoVisible" . "HardwareInfo")
    ("batteryInfoVisible" . "BatteryInfo")
    ("notificationVisible" . "Notification")
    ("layerInformationVisible" . "LayerInformation")
    ("ControlCenterVisible" . "ControlCenter")
    ("recentlyUsedVisible" . "RecentlyUsed")
    ("exploitDeckVisible" . "ExploitDeck")
    ("hardwareGraphState" . "HardwareGraph")
    ("filesystemGraphState" . "FilesystemGraph")
    ("desktopIconsVisible" . "DesktopIcons")
    ("notificationVerbosityState" . "NotificationVerbosity")
    ("notificationDNDState" . "NotificationDND")
    ("audioControlVerbosityState" . "AudioControlVerbosity")
    ("controlKeyState" . "ControlKey")
    ("musicPlayerVisible" . "MusicPlayer"))
  "Cache key paired with the AGS request name, as in the TSX state map.")

(defparameter *global-state* nil
  "The loaded state table. Load it with LOAD-GLOBAL-STATE.")

(defun load-global-state ()
  "Read the global state, merging the stored values over the defaults.

Every key defaults to true except the music player, which starts collapsed.
A cache written before a key existed reads as its default instead of NIL."
  (let ((stored (read-json *global-state-json* nil))
        (table (make-hash-table :test #'equal)))
    (dolist (pair *state-keys*)
      (setf (gethash (car pair) table) t))
    (setf (gethash "musicPlayerVisible" table) nil)
    (when (hash-table-p stored)
      (maphash (lambda (key value)
                 ;; Presence, not truth: a stored false is a real value.
                 (when (nth-value 1 (gethash key table))
                   (setf (gethash key table) (and value t))))
               stored))
    (setf *global-state* table)
    table))

(defun state-value (cache-key)
  "Read one boolean from the loaded state."
  (unless *global-state* (load-global-state))
  (gethash cache-key *global-state*))

(defun (setf state-value) (value cache-key)
  (unless *global-state* (load-global-state))
  (setf (gethash cache-key *global-state*) (and value t))
  (write-json *global-state-json* *global-state*)
  value)

(defun toggle-state (cache-key)
  "Flip one boolean, persist it, and return the new value."
  (setf (state-value cache-key) (not (state-value cache-key))))

(defun state-request-name (cache-key)
  (cdr (assoc cache-key *state-keys* :test #'string=)))

;;;; --- reading the AGS state ----------------------------------------------

(defun request-state (request-name &key (cache-key nil))
  "Ask the running AGS instance for REQUEST-NAME, falling back to the cache.

A standalone window usually has no AGS bus, so the cached value is the honest
answer rather than a failure."
  (let* ((output (run-command-raw
                  (format nil "ags request \"get ~a\" 2>/dev/null" request-name)))
         (text (and output (string-downcase (string-trim '(#\Newline #\Space)
                                                         output)))))
    (cond
      ((string= text "true") t)
      ((string= text "false") nil)
      (cache-key (state-value cache-key))
      (t nil))))

(defun request-toggle (request-name)
  "Ask the running AGS instance to toggle REQUEST-NAME."
  (run-command-raw (format nil "ags request \"toggle ~a\" 2>/dev/null" request-name)))

;;;; --- rolling windows ----------------------------------------------------

(defun update-rolling-window (previous new-value max-points)
  "Append NEW-VALUE to PREVIOUS, dropping the oldest past MAX-POINTS.

PREVIOUS is a vector; the result is a new vector."
  (let* ((old (coerce previous 'vector))
         (total (1+ (length old)))
         (result (make-array (min total max-points) :adjustable t
                                                :fill-pointer (min total max-points))))
    (if (> total max-points)
        (progn
          (loop for index from 1 below (length old)
                for target from 0
                do (setf (aref result target) (aref old index)))
          (setf (aref result (1- max-points)) new-value))
        (progn
          (loop for index from 0 below (length old)
                do (setf (aref result index) (aref old index)))
          (setf (aref result (1- total)) new-value)))
    result))

;;;; --- array reorder ------------------------------------------------------

(defun move-to-first (items item-id &key (key #'identity))
  "Move the ITEM-ID entry of ITEMS to the front. Returns a new list."
  (let ((index (position item-id items :key key :test #'equal)))
    (if (and index (plusp index))
        (append (list (nth index items))
                (subseq items 0 index)
                (subseq items (1+ index)))
        items)))

(defun move-to-last (items item-id &key (key #'identity))
  "Move the ITEM-ID entry of ITEMS to the end. Returns a new list."
  (let ((index (position item-id items :key key :test #'equal)))
    (if (and index (< index (1- (length items))))
        (append (subseq items 0 index)
                (subseq items (1+ index))
                (list (nth index items)))
        items)))

;;;; --- formatting ---------------------------------------------------------

(defun format-bytes (bytes &key (decimals 2))
  (if (zerop bytes)
      "0 Bytes"
      (let* ((units #("Bytes" "KB" "MB" "GB" "TB" "PB" "EB" "ZB" "YB"))
             (exponent (min (1- (length units))
                            (floor (log bytes 1024))))
             (scaled (/ (float bytes) (expt 1024 exponent))))
        (format nil "~,vf ~a" decimals scaled (aref units exponent)))))

(defun format-time (unix-seconds &key (format-string "%H:%M"))
  (let* ((date-time (gir:invoke (glib "DateTime" 'new-from-unix-local)
                                unix-seconds)))
    (or (gir:invoke (date-time 'format) format-string)
        "")))

(defun hex-to-rgba (hex &key (alpha 1.0d0))
  "Return (values red green blue alpha) in the 0..1 range."
  (let ((clean (string-left-trim "#" hex)))
    (values (/ (parse-integer clean :start 0 :end 2 :radix 16) 255.0d0)
            (/ (parse-integer clean :start 2 :end 4 :radix 16) 255.0d0)
            (/ (parse-integer clean :start 4 :end 6 :radix 16) 255.0d0)
            (max 0.0d0 (min 1.0d0 alpha)))))

(defun create-random-string (length)
  "A random alphanumeric string, used for per-instance window names."
  (let ((characters "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"))
    (with-output-to-string (stream)
      (loop repeat length
            do (write-char (char characters (random (length characters)))
                           stream)))))

;;;; --- audio --------------------------------------------------------------

(defparameter *audio-dir*
  (namestring (merge-pathnames ".config/ags/assets/audio/" *home-dir*))
  "The sound asset directory.")

(defparameter *sound-coalesce-milliseconds* 13
  "Minimum gap between two requests for the same sound.")

(defparameter *last-sound* nil
  "Plist of the last request, as (:file path :at milliseconds).")

(defun play-sound (file-name &key (delay-milliseconds 100))
  "Play a sound from the audio directory, coalescing repeats.

Tries paplay, then aplay, each under timeout -k so a blocked player cannot
outlive the request. Errors are logged, never raised: every caller is a click
or hover handler.
"
  (let* ((path (namestring (merge-pathnames file-name *audio-dir*)))
         (now (get-internal-real-time))
         (last *last-sound*))
    (unless (and last
                 (string= (getf last :file) path)
                 (< (/ (* 1000 (- now (getf last :at)))
                       internal-time-units-per-second)
                    *sound-coalesce-milliseconds*))
      (setf *last-sound* (list :file path :at now))
      (add-timeout
       delay-milliseconds
       (lambda ()
         (run-command-async
          (format nil "timeout -k 1 3 paplay ~s 2>/dev/null || timeout -k 1 3 aplay ~s 2>/dev/null"
                  path path)
          (lambda (output)
            (declare (ignore output)))))))))

(defun copy-to-clipboard (text &key (feedback t))
  "Put TEXT on the clipboard and play the confirmation sound."
  (when (and text (plusp (length text)))
    (let* ((display (gir:invoke (gotk "Display" 'get-default)))
           (clipboard (and display (gir:invoke (display 'get-clipboard)))))
      (when clipboard
        (gir:invoke (clipboard 'set-text) text)
        (when feedback (play-sound "granted.wav"))))))

;;;; --- local network ------------------------------------------------------

(defun local-ip ()
  "The address of the interface the default route uses, or \"Disconnected\"."
  (let ((output (run-command-raw
                 "ip route get 1.1.1.1 2>/dev/null | awk '{print $7; exit}'")))
    (if (or (null output) (string= output "-") (zerop (length output)))
        "Disconnected"
        output)))

(defun gateway-ip ()
  "The default gateway, or \"Unknown\"."
  (let ((output (run-command-raw
                 "ip route 2>/dev/null | awk '/default/ {print $3; exit}'")))
    (if (or (null output) (string= output "-") (zerop (length output)))
        "Unknown"
        output)))

;;;; --- dashboard card order ----------------------------------------------

(defparameter *dashboard-card-ids*
  '("notification" "control-center" "exploit-deck" "recently-used")
  "The default card order.")

(defun dashboard-card-order ()
  "The saved card order, or the default when the cache is empty or stale."
  (let* ((stored (read-json *dashboard-cards-order-json* *dashboard-card-ids*))
         (known (remove-if-not (lambda (id) (member id *dashboard-card-ids*
                                                   :test #'string=))
                              stored))
         (missing (remove-if (lambda (id) (member id known :test #'string=))
                             *dashboard-card-ids*)))
    ;; A cache from before a card existed keeps the known ids in their saved
    ;; order and appends the new ones, instead of dropping them.
    (append known missing)))

(defun move-dashboard-card (item-id direction)
  "Move ITEM-ID first or last in the saved order, and persist it."
  (let* ((order (dashboard-card-order))
         (updated (ecase direction
                    (:first (move-to-first order item-id))
                    (:last (move-to-last order item-id)))))
    (write-json *dashboard-cards-order-json* updated)
    updated))
