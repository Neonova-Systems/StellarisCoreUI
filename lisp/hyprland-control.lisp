;;;; hyprland-control.lisp --- the gap and brightness panel.
;;;;
;;;; Ports card/control-center/hyprland-control.tsx.
;;;;
;;;; Gaps are not on AstalHyprland, so they are read with hyprctl and written
;;;; through the shell scripts. Brightness is read once and never polled: a
;;;; poll would overwrite the slider mid-drag, which once inflated the value.

(load (merge-pathnames "state.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "card-kit.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (glib "GLib" "2.0"))

(defparameter *script-dir*
  (namestring (merge-pathnames ".config/ags/scripts/" *home-dir*)))

(defparameter *max-gap* 100)
(defparameter *gap-debounce-ms* 40)
(defparameter *brightness-debounce-ms* 40)

(defparameter *inner-gap* 0)
(defparameter *outer-gap* 0)
(defparameter *brightness* 0)
(defparameter *brightness-available* nil)

(defparameter *gap-slider* nil)
(defparameter *brightness-slider* nil)
(defparameter *gap-labels* (make-hash-table :test #'equal))

(defun set-brightness-label (text)
  (let ((label (gethash "BRIGHTNESS" *value-labels*)))
    (when label
      (set-introspection-property label 'label text))))

;;;; --- gaps ---------------------------------------------------------------

(defun read-gap-option (option)
  "Read a gap size from hyprctl. Returns 0 when the answer is unusable."
  (let* ((text (run-command-raw (format nil "hyprctl getoption ~a -j 2>/dev/null"
                                        option)))
         (parsed (and text (handler-case (json-read-string text)
                             (error () nil))))
         (css (and (hash-table-p parsed) (gethash "css" parsed)))
         (first (and css (stringp css)
                     (first (uiop:split-string (string-trim " " css)
                                               :separator '(#\Space))))))
    (or (ignore-errors (parse-integer first :junk-allowed t)) 0)))

(defun refresh-gaps ()
  (setf *inner-gap* (read-gap-option "general:gaps_in")
        *outer-gap* (read-gap-option "general:gaps_out"))
  (when *gap-slider*
    (slider-set-value *gap-slider* *inner-gap*))
  (dolist (name '("INNER GAP" "OUTER GAP"))
    (let ((label (gethash name *gap-labels*)))
      (when label
        (set-introspection-property
         label 'label
         (princ-to-string (if (string= name "INNER GAP")
                              *inner-gap* *outer-gap*)))))))

(defun apply-gaps (percent)
  (let ((clamped (max 0 (min *max-gap* (round percent)))))
    (unless (< (abs (- clamped *inner-gap*)) 1)
      (setf *inner-gap* clamped)
      (add-timeout
       *gap-debounce-ms*
       (lambda ()
         (run-command-async
          (format nil "bash ~aset-innergap-ratio ~a" *script-dir* *inner-gap*)
          (lambda (output)
            (check-type output string "shell output")
            (refresh-gaps))))))))

;;;; --- brightness ---------------------------------------------------------

(defun refresh-brightness ()
  (run-command-async
   (format nil "bash ~aget-brightness" *script-dir*)
   (lambda (output)
     (check-type output string "shell output")
     (let ((value (ignore-errors (parse-integer (string-trim " " output)
                                                :junk-allowed t))))
       (if value
           (progn
             (setf *brightness* value *brightness-available* t)
             (set-brightness-label (princ-to-string value))
             (when *brightness-slider*
               (slider-set-value *brightness-slider* value)))
           (progn
             (setf *brightness-available* nil)
             (set-brightness-label "N/A")))))))

(defun apply-brightness (percent)
  (let ((clamped (max 0 (min 100 (round percent)))))
    (unless (= clamped *brightness*)
      (setf *brightness* clamped)
      (add-timeout
       *brightness-debounce-ms*
       (lambda ()
         (run-command-async
          (format nil "bash ~aset-brightness ~a" *script-dir* *brightness*)
          (lambda (output)
            (check-type output string "shell output")
            ;; The script floors 0 to 1 and echoes what the device accepted.
            (let ((applied (ignore-errors
                             (parse-integer (string-trim " " output)
                                            :junk-allowed t))))
              (cond
                ((and applied (/= applied *brightness*))
                 (setf *brightness* applied)
                 (set-brightness-label (princ-to-string applied))
                 (when *brightness-slider*
                   (slider-set-value *brightness-slider* applied)))
                ((null applied) (refresh-brightness)))))))))))

;;;; --- the panel ----------------------------------------------------------

(defun make-hyprland-control (parent)
  "The chamfered gap and brightness panel."
  (let* ((outer (with-introspection-box (outer parent gtk) :vertical))
         (overlay (gir:invoke (gtk "Overlay" 'new)))
         (plate (gir:invoke (gtk "DrawingArea" 'new)))
         (content (with-introspection-box (content overlay gtk)
                    :vertical :spacing 7 :attach nil)))
    (set-introspection-property outer 'margin-top 10)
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
    (set-introspection-property plate 'content-height 150)
    (set-introspection-property plate 'hexpand t)
    (set-introspection-property plate 'halign (gir:nget gtk "Align" :fill))
    (set-introspection-property plate 'valign (gir:nget gtk "Align" :fill))
    (call-introspection-method overlay 'set-child plate)
    (add-introspection-overlay-child overlay content)
    (set-introspection-property content 'halign (gir:nget gtk "Align" :fill))
    (set-introspection-property content 'hexpand t)
    (set-introspection-property content 'vexpand t)
    ;; Header.
    (let ((header (with-introspection-box (header content gtk)
                    :horizontal :spacing 5)))
      (set-introspection-property header 'valign (gir:nget gtk "Align" :start))
      (set-introspection-property header 'halign (gir:nget gtk "Align" :start))
      (append-introspection-children
       header
       (make-introspection-image
        gtk (namestring (merge-pathnames "ornament/frame-01.svg" *asset-dir*))
        :pixel-size 15)
       (let ((label (with-introspection-label (label gtk "HYPRLAND CONTROL")
                      :halign :start)))
         (gir:invoke (label 'add-css-class) "title")
         (gir:invoke (label 'add-css-class) "text-uppercase")
         (gir:invoke (label 'add-css-class) "font-main")
         label)
       (make-utility-button
        (namestring (merge-pathnames "icon/mdi--keyboard.svg" *asset-dir*))
        :pixel-size 8
        :tooltip (format nil "Open wev event viewer~%~
Display keyboard inputs, keycodes,~%and key bindings in real-time")
        :on-clicked (lambda ()
                      (run-command-async "foot -e wev"
                                         (lambda (o) (declare (ignore o))))))))
    ;; Gap sliders.
    (let ((row (with-introspection-box (row content gtk)
                 :horizontal :spacing 8 :css-class "volume-control-row")))
      (set-introspection-property row 'halign (gir:nget gtk "Align" :fill))
      (set-introspection-property row 'hexpand t)
      (let ((entries (with-introspection-box (entries row gtk)
                        :horizontal :spacing 12 :css-class "entry")))
        (dolist (label-text '("INNER GAP" "OUTER GAP"))
          (make-entry entries label-text "0")
          (setf (gethash label-text *gap-labels*)
                (gethash label-text *value-labels*))))
      (setf *gap-slider* (make-slider row :value 0 :on-change #'apply-gaps)))
    ;; Brightness slider.
    (let ((row (with-introspection-box (row content gtk)
                 :horizontal :spacing 8 :css-class "volume-control-row")))
      (set-introspection-property row 'halign (gir:nget gtk "Align" :fill))
      (set-introspection-property row 'hexpand t)
      (let ((entries (with-introspection-box (entries row gtk)
                        :horizontal :spacing 12 :css-class "entry")))
        (make-entry entries "BRIGHTNESS" "N/A"))
      (setf *brightness-slider*
            (make-slider row :value 0 :on-change #'apply-brightness)))
    ;; Focused client and workspace, refreshed by a 1 s poll.
    (let ((client-row (with-introspection-box (client-row content gtk)
                         :vertical :spacing 6 :css-class "entry")))
      (make-entry client-row "TITLE" "-")
      (make-entry client-row "CLASS" "-")
      (make-entry client-row "STATE" "-"))
    (let ((workspace-row (with-introspection-box (workspace-row content gtk)
                           :horizontal :spacing 10 :css-class "entry")))
      (set-introspection-property workspace-row 'halign (gir:nget gtk "Align" :fill))
      (make-entry workspace-row "WORKSPACE" "-")
      (make-entry workspace-row "MONITOR" "-")
      (make-entry workspace-row "CLIENTS" "-"))
    (labels ((refresh-focus ()
               (let* ((text (run-command-raw "hyprctl activewindow -j 2>/dev/null"))
                      (client (and text (handler-case (json-read-string text)
                                          (error () nil))))
                      (workspace-text (run-command-raw
                                       "hyprctl activeworkspace -j 2>/dev/null"))
                      (workspace (and workspace-text
                                      (handler-case (json-read-string workspace-text)
                                        (error () nil)))))
                 (flet ((set-label (name value)
                          (let ((label (gethash name *value-labels*)))
                            (when label
                              (set-introspection-property label 'label value)))))
                   (when (hash-table-p client)
                     (set-label "TITLE" (or (gethash "title" client) "-"))
                     (set-label "CLASS" (or (gethash "class" client) "-"))
                     (set-label "STATE" (if (gethash "floating" client)
                                            "FLOATING" "TILED")))
                   (when (hash-table-p workspace)
                     (let ((id (gethash "id" workspace))
                           (name (gethash "name" workspace)))
                       (set-label "WORKSPACE"
                                  (if (and name (not (string= name (princ-to-string id))))
                                      (format nil "~a [~a]" id name)
                                      (princ-to-string id)))
                       (set-label "MONITOR" (or (gethash "monitor" workspace) "N/A"))
                       (set-label "CLIENTS"
                                  (princ-to-string
                                   (or (gethash "windows" workspace) 0)))))))))
      (refresh-gaps)
      (refresh-brightness)
      (refresh-focus)
      (add-repeating-timeout 2500 #'refresh-gaps)
      (add-repeating-timeout 1000 #'refresh-focus))
    outer))
