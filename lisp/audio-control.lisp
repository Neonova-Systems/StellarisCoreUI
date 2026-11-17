;;;; audio-control.lisp --- the speaker and microphone panel.
;;;;
;;;; Ports card/control-center/audio-control.tsx.

(load (merge-pathnames "state.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "card-kit.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (glib "GLib" "2.0"))

(defparameter *volume-debounce-ms* 30)

(defparameter *speaker-volume* 0)
(defparameter *speaker-muted* nil)
(defparameter *mic-volume* 0)
(defparameter *mic-muted* nil)
(defparameter *verbose-audio* nil)

(defparameter *speaker-slider* nil)
(defparameter *mic-slider* nil)
(defparameter *sink-props-labels* (make-hash-table :test #'equal))

;;;; --- wp-dump helpers ----------------------------------------------------

(defun pw-object-props (object)
  (or (and (hash-table-p (gethash "info" object))
           (gethash "props" (gethash "info" object)))
      (gethash "props" object)))

(defun pw-object-metadata (object)
  (or (and (hash-table-p (gethash "info" object))
           (gethash "metadata" (gethash "info" object)))
      (gethash "metadata" object)))

(defun pw-default-node-name (objects key)
  "The default sink or source node name from PipeWire's metadata object."
  (let ((meta (find-if (lambda (object)
                         (and (equal (gethash "type" object)
                                     "PipeWire:Interface:Metadata")
                              (let ((props (pw-object-props object)))
                                (and (hash-table-p props)
                                     (string= (or (gethash "metadata.name" props) "")
                                              "default")))))
                       objects)))
    (when meta
      (let* ((rows (pw-object-metadata meta))
             (row (find-if (lambda (entry)
                             (string= (or (gethash "key" entry) "") key))
                           rows))
             (value (and row (gethash "value" row))))
        (cond
          ((hash-table-p value) (or (gethash "name" value) ""))
          ((stringp value)
           (let ((parsed (handler-case (json-read-string value) (error () nil))))
             (if (hash-table-p parsed) (or (gethash "name" parsed) "") "")))
          (t ""))))))

(defun pick-or-na (value)
  (let ((text (cond ((stringp value) value)
                    ((numberp value) (princ-to-string value))
                    (t ""))))
    (if (plusp (length (string-trim " " text))) (string-trim " " text) "N/A")))

(defun refresh-device-info ()
  (run-command-async
   "pw-dump 2>/dev/null"
   (lambda (output)
     (check-type output string "shell output")
     (let* ((objects (handler-case (json-read-string output) (error () nil)))
            (sink-name (and (listp objects) (pw-default-node-name objects "default.audio.sink")))
            (source-name (and (listp objects)
                              (pw-default-node-name objects "default.audio.source")))
            (find-node (lambda (name)
                         (find-if (lambda (object)
                                    (and (equal (gethash "type" object)
                                                "PipeWire:Interface:Node")
                                         (let ((props (pw-object-props object)))
                                           (and (hash-table-p props)
                                                (string= (or (gethash "node.name" props) "")
                                                         (or name ""))))))
                                  objects))))
       (flet ((set-label (name value)
                (let ((label (gethash name *value-labels*)))
                  (when label
                    (set-introspection-property label 'label value)))))
         (let ((sink (funcall find-node sink-name))
               (source (funcall find-node source-name)))
           (dolist (spec (list (cons "SINK NAME" (cons sink "node.name"))
                               (cons "SINK LABEL" (cons sink "node.description"))
                               (cons "SINK CLASS" (cons sink "media.class"))
                               (cons "SINK PATH" (cons sink "object.path"))
                               (cons "SOURCE NAME" (cons source "node.name"))
                               (cons "SOURCE LABEL" (cons source "node.description"))
                               (cons "SOURCE CLASS" (cons source "media.class"))
                               (cons "SOURCE PATH" (cons source "object.path"))))
             (let* ((object (car (cdr spec)))
                    (property (cdr (cdr spec)))
                    (props (and object (pw-object-props object))))
               (set-label (car spec)
                          (pick-or-na (and (hash-table-p props)
                                           (gethash property props))))))))))))

;;;; --- volume -------------------------------------------------------------

(defun refresh-volume (target)
  "Read a PipeWire volume. Returns (values percent muted)."
  (let ((output (run-command-raw (format nil "wpctl get-volume ~a 2>/dev/null"
                                         target))))
    (let* ((start (position-if (lambda (character)
                                 (or (digit-char-p character) (char= character #\.)))
                               output))
           (end (and start (position-if-not
                            (lambda (character)
                              (or (digit-char-p character) (char= character #\.)))
                            output :start start)))
           (number (and start (ignore-errors
                               (read-from-string output nil nil
                                                 :start start :end end))))
           (percent (if (numberp number)
                        (max 0 (min 100 (round (* 100 number))))
                        0))
           (muted (and output (search "[MUTED]" output) t)))
      (values percent muted))))

(defun set-volume (target percent)
  (run-command-async
   (format nil "wpctl set-volume ~a ~,2f" target (/ percent 100.0))
   (lambda (output) (declare (ignore output)))))

(defun toggle-mute (target)
  (run-command-async
   (format nil "wpctl set-mute ~a toggle" target)
   (lambda (output) (declare (ignore output)))))

(defun speaker-target () "@DEFAULT_AUDIO_SINK@")
(defun mic-target () "@DEFAULT_AUDIO_SOURCE@")

(defun set-volume-label (name percent)
  (let ((label (gethash name *value-labels*)))
    (when label
      (set-introspection-property label 'label (format nil "~a%" percent)))))

(defun refresh-speaker ()
  (multiple-value-bind (percent muted) (refresh-volume (speaker-target))
    (setf *speaker-volume* percent *speaker-muted* muted)
    (set-volume-label "SPEAKER VOL" percent)
    (when *speaker-slider* (slider-set-value *speaker-slider* percent))))

(defun refresh-mic ()
  (multiple-value-bind (percent muted) (refresh-volume (mic-target))
    (setf *mic-volume* percent *mic-muted* muted)
    (set-volume-label "MIC VOL" percent)
    (when *mic-slider* (slider-set-value *mic-slider* percent))))

(defun apply-speaker-volume (percent)
  (let ((clamped (max 0 (min 100 (round percent)))))
    (unless (< (abs (- clamped *speaker-volume*)) 1)
      (setf *speaker-volume* clamped)
      (add-timeout *volume-debounce-ms*
                   (lambda ()
                     (set-volume (speaker-target) *speaker-volume*)
                     (add-timeout 120 #'refresh-speaker))))))

(defun apply-mic-volume (percent)
  (let ((clamped (max 0 (min 100 (round percent)))))
    (unless (< (abs (- clamped *mic-volume*)) 1)
      (setf *mic-volume* clamped)
      (add-timeout *volume-debounce-ms*
                   (lambda ()
                     (set-volume (mic-target) *mic-volume*)
                     (add-timeout 120 #'refresh-mic))))))

;;;; --- the panel ----------------------------------------------------------

(defun make-audio-control (parent)
  "The chamfered speaker and microphone panel."
  (let* ((outer (with-introspection-box (outer parent gtk) :vertical))
         (overlay (gir:invoke (gtk "Overlay" 'new)))
         (plate (gir:invoke (gtk "DrawingArea" 'new)))
         (content (with-introspection-box (content overlay gtk)
                    :vertical :spacing 7 :attach nil)))
    (append-introspection-children outer overlay)
    (gir:invoke (plate 'set-draw-func)
                (cffi:callback draw-chamfer)
                (make-trampoline
                 (lambda (cr width height)
                   (draw-chamfered-background
                    cr width height
                    :notch-size 13
                    :notches '(:bottom-right)
                    :background '(0.0d0 0.0d0 0.0d0 0.13d0)
                    :border '(0.043d0 0.071d0 0.2d0 1.0d0)
                    :border-size 1.7d0)))
                (cffi:callback destroy-nothing))
    (set-introspection-property plate 'content-height (if *verbose-audio* 220 120))
    (set-introspection-property plate 'hexpand t)
    (set-introspection-property plate 'halign (gir:nget gtk "Align" :fill))
    (set-introspection-property plate 'valign (gir:nget gtk "Align" :fill))
    (call-introspection-method overlay 'set-child plate)
    (add-introspection-overlay-child overlay content)
    (set-introspection-property content 'halign (gir:nget gtk "Align" :fill))
    (set-introspection-property content 'hexpand t)
    (set-introspection-property content 'vexpand t)
    ;; Header with the two buttons.
    (let ((header (with-introspection-box (header content gtk)
                    :horizontal :spacing 5)))
      (set-introspection-property header 'valign (gir:nget gtk "Align" :start))
      (append-introspection-children
       header
       (make-introspection-image
        gtk (namestring (merge-pathnames "ornament/frame-01.svg" *asset-dir*))
        :pixel-size 15)
       (let ((label (with-introspection-label (label gtk "AUDIO CONTROL")
                      :halign :start)))
         (gir:invoke (label 'add-css-class) "title")
         (gir:invoke (label 'add-css-class) "text-uppercase")
         (gir:invoke (label 'add-css-class) "font-main")
         label)
       (make-utility-button
        (namestring (merge-pathnames "icon/majesticons--open.svg" *asset-dir*))
        :pixel-size 8
        :tooltip "Open audio settings [pavucontrol]"
        :on-clicked (lambda ()
                      (run-command-async "/usr/bin/env pavucontrol"
                                         (lambda (o) (declare (ignore o))))))
       (make-utility-button
        (namestring (merge-pathnames
                     (if *verbose-audio* "icon/mdi--eye.svg" "icon/mdi--eye-off.svg")
                     *asset-dir*))
        :pixel-size 8
        :tooltip "Hide detailed audio device information for a cleaner, compact view"
        :on-clicked (lambda ()
                      (setf *verbose-audio* (toggle-state "audioControlVerbosity"))
                      (set-introspection-property plate 'content-height
                                                  (if *verbose-audio* 220 120))))))
    ;; Detailed device info, only when verbosity is on.
    (let ((details (with-introspection-box (details content gtk)
                     :horizontal :spacing 5 :css-class "entry")))
      (set-introspection-property details 'halign (gir:nget gtk "Align" :fill))
      (set-introspection-property details 'visible *verbose-audio*)
      (dolist (column-spec '(("SINK NAME" "SINK CLASS")
                             ("SINK LABEL" "SINK PATH")
                             ("SOURCE NAME" "SOURCE CLASS")
                             ("SOURCE LABEL" "SOURCE PATH")))
        (let ((column (with-introspection-box (column details gtk)
                        :vertical :spacing 8)))
          (set-introspection-property column 'halign (gir:nget gtk "Align" :fill))
          (set-introspection-property column 'hexpand t)
          (make-entry column (first column-spec) "N/A")
          (make-entry column (second column-spec) "N/A"))))
    ;; Volume rows.
    (let ((speaker-row (with-introspection-box (speaker-row content gtk)
                         :horizontal :spacing 8 :css-class "volume-control-row")))
      (set-introspection-property speaker-row 'halign (gir:nget gtk "Align" :fill))
      (set-introspection-property speaker-row 'hexpand t)
      (set-introspection-property speaker-row 'vexpand t)
      (let ((button (gir:invoke (gtk "Button" 'new)))
            (entries (with-introspection-box (entries speaker-row gtk)
                       :horizontal :css-class "entry")))
        (gir:invoke (button 'add-css-class) "volume-mute-button")
        (gir:invoke (button 'add-css-class) "clickable")
        (let ((label (with-introspection-label (label gtk "speaker")
                      :halign :center)))
          (call-introspection-method button 'set-child label)
          (connect-introspection-signal
           button "clicked"
           (lambda (&rest arguments)
             (declare (ignore arguments))
             (toggle-mute (speaker-target))
             (add-timeout 150 #'refresh-speaker))))
        (append-introspection-children speaker-row button)
        (make-entry entries "SPEAKER VOL" "0%")
        (setf *speaker-slider* (make-slider speaker-row :value 0
                                           :on-change #'apply-speaker-volume))))
    (let ((mic-row (with-introspection-box (mic-row content gtk)
                     :horizontal :spacing 8 :css-class "volume-control-row")))
      (set-introspection-property mic-row 'halign (gir:nget gtk "Align" :fill))
      (set-introspection-property mic-row 'hexpand t)
      (set-introspection-property mic-row 'vexpand t)
      (let ((button (gir:invoke (gtk "Button" 'new)))
            (entries (with-introspection-box (entries mic-row gtk)
                       :horizontal :css-class "entry")))
        (gir:invoke (button 'add-css-class) "volume-mute-button")
        (gir:invoke (button 'add-css-class) "clickable")
        (let ((label (with-introspection-label (label gtk "microphone")
                      :halign :center)))
          (call-introspection-method button 'set-child label)
          (connect-introspection-signal
           button "clicked"
           (lambda (&rest arguments)
             (declare (ignore arguments))
             (toggle-mute (mic-target))
             (add-timeout 150 #'refresh-mic))))
        (append-introspection-children mic-row button)
        (make-entry entries "MIC VOL" "0%")
        (setf *mic-slider* (make-slider mic-row :value 0
                                       :on-change #'apply-mic-volume))))
    (add-timeout 300 (lambda () (refresh-speaker) (refresh-mic) (refresh-device-info)))
    (add-repeating-timeout 1000 (lambda () (refresh-speaker) (refresh-mic)))
    (add-repeating-timeout 33000 #'refresh-device-info)
    outer))
