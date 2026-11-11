;;;; controls.lisp --- the control-centre widgets.
;;;;
;;;; Ports card/control-center/{network-control,bluetooth-control,control-key}.tsx.

(load (merge-pathnames "state.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "card-kit.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

;;;; --- a titled chamfered row ---------------------------------------------

(defun make-control-row (parent title icon-path tooltip command &key (title-css ""))
  "A chamfered panel with an icon, a title and an open button.

This is the shape shared by network-control and bluetooth-control."
  (let* ((outer (with-introspection-box (outer parent gtk) :vertical))
         (overlay (gir:invoke (gtk "Overlay" 'new)))
         (plate (gir:invoke (gtk "DrawingArea" 'new)))
         (content (with-introspection-box (content overlay gtk)
                    :vertical :spacing 5 :attach nil)))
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
    (set-introspection-property plate 'content-height 50)
    (set-introspection-property plate 'hexpand t)
    (set-introspection-property plate 'halign (gir:nget gtk "Align" :fill))
    (set-introspection-property plate 'valign (gir:nget gtk "Align" :fill))
    (call-introspection-method overlay 'set-child plate)
    (add-introspection-overlay-child overlay content)
    (let ((header (with-introspection-box (header content gtk)
                    :horizontal :spacing 5)))
      (set-introspection-property header 'valign (gir:nget gtk "Align" :start))
      (set-introspection-property header 'halign (gir:nget gtk "Align" :start))
      (append-introspection-children
       header
       (make-introspection-image
        gtk (namestring (merge-pathnames "ornament/frame-01.svg" *asset-dir*))
        :pixel-size 15)
       (let ((label (with-introspection-label (label gtk title) :halign :start)))
         (gir:invoke (label 'add-css-class) "title")
         (gir:invoke (label 'add-css-class) "text-uppercase")
         (gir:invoke (label 'add-css-class) "font-main")
         (when (plusp (length title-css))
           (gir:invoke (label 'add-css-class) title-css))
         label)
       (make-utility-button
        (namestring (merge-pathnames icon-path *asset-dir*))
        :pixel-size 8
        :tooltip tooltip
        :on-clicked (lambda () (run-command-async command (lambda (o) (declare (ignore o))))))))
    outer))

(defun make-network-control (parent)
  (make-control-row
   parent "NETWORK CONTROL"
   (namestring (merge-pathnames "icon/majesticons--open.svg" *asset-dir*))
   (format nil "Open nmtui for network management~%~
Configure WiFi connections,~%edit network settings")
   "foot -e nmtui"))

(defun make-bluetooth-control (parent)
  (make-control-row
   parent "BLUETOOTH CONTROL"
   (namestring (merge-pathnames "icon/majesticons--open.svg" *asset-dir*))
   (format nil "Open Blueman manager~%~
Pair, connect, and configure~%Bluetooth devices")
   "/usr/bin/env blueman-manager"))

;;;; --- the control-key grid -----------------------------------------------

(defstruct control-entry
  name
  command
  description
  index)

(defparameter *control-entries*
  (list
   (make-control-entry :index 1 :name "Open Powermenu"
                       :command "ags run ~/.config/ags/window/context-menu/power-menu.tsx --gtk 4"
                       :description "Show options to shutdown, restart, or log out.")
   (make-control-entry :index 2 :name "Scan Text"
                       :command "bash ~/.config/ags/scripts/scan-text"
                       :description "Scan and copy text from an area of the screen (OCR).")
   (make-control-entry :index 3 :name "Scan QR"
                       :command "bash ~/.config/ags/scripts/scan-qr"
                       :description "Scan a QR code from the screen or webcam.")
   (make-control-entry :index 4 :name "Switch Window" :command ""
                       :description "List and switch between all open windows.")
   (make-control-entry :index 5 :name "Change Wallpaper" :command ""
                       :description "Open the wallpaper selector to change your background.")
   (make-control-entry :index 6 :name "None" :command "" :description "")
   (make-control-entry :index 7 :name "Kill Application" :command "hyprctl kill"
                       :description "Force-quit an unresponsive application by clicking on it.")
   (make-control-entry :index 8 :name "Screen Record"
                       :command "bash ~/.config/ags/scripts/record-screen toggle"
                       :description "Start or stop recording a video of the screen.")
   (make-control-entry :index 9 :name "Color Picker"
                       :command "zsh -ic 'autoload colorpicker && colorpicker | wl-copy'"
                       :description "Select a color from anywhere on your screen.")
   (make-control-entry :index 10 :name "Cursor Zoom" :command ""
                       :description "Magnify the area around the cursor for visibility.")
   (make-control-entry :index 11 :name "None" :command "" :description "")
   (make-control-entry :index 12 :name "None" :command "" :description ""))
  "The twelve fixed control-key slots.")

(defun control-entry-clicked (entry)
  (let ((command (control-entry-command entry)))
    (when (plusp (length command))
      (run-command-async command (lambda (output) (declare (ignore output)))))
    (play-sound "enter.wav")))

(defun make-control-cell (parent entry alt)
  "One numbered tile with its hex tag, name and random tail."
  (let ((button (gir:invoke (gtk "Button" 'new)))
        (container (gir:invoke (gtk "Overlay" 'new))))
    (gir:invoke (container 'add-css-class) "container")
    (gir:invoke (container 'add-css-class) "border")
    (let ((body (with-introspection-box (body container gtk)
                  :vertical :attach nil)))
      (set-introspection-property body 'halign (gir:nget gtk "Align" :fill))
      (set-introspection-property body 'vexpand t)
      (gir:invoke (body 'add-css-class) (if alt "alt-entry" "entry"))
      (let ((top (with-introspection-box (top body gtk) :horizontal)))
        (set-introspection-property top 'halign (gir:nget gtk "Align" :fill))
        (set-introspection-property top 'vexpand t)
        (append-introspection-children
         top
         (with-introspection-label (index gtk (format nil "~a." (control-entry-index entry)))
           :halign :start)
         (with-introspection-box (spacer top gtk) :horizontal)
         (with-introspection-label
             (tag gtk (string-upcase (format nil "0x~a" (create-random-string 3))))
           :halign :end)))
      (let ((name (with-introspection-label (name gtk (control-entry-name entry))
                    :halign :center)))
        (gir:invoke (name 'add-css-class) "title-content")
        (set-introspection-property name 'vexpand t)
        (set-introspection-property name 'wrap t)
        (append-introspection-children body name))
      (let ((tail (with-introspection-label
                      (tail gtk (create-random-string 13)) :halign :fill)))
        (gir:invoke (tail 'add-css-class) "text-uppercase")
        (set-introspection-property tail 'valign (gir:nget gtk "Align" :end))
        (set-introspection-property tail 'vexpand t)
        (append-introspection-children body tail))
      (add-introspection-overlay-child container body))
    (call-introspection-method button 'set-child container)
    (connect-introspection-signal
     button "clicked"
     (lambda (&rest arguments)
       (declare (ignore arguments))
       (control-entry-clicked entry)))
    (append-introspection-children parent button)
    button))

(defun make-control-key (parent)
  "Two rows of six numbered tiles, toggled by the ControlKey state."
  (let ((root (with-introspection-box (root parent gtk) :vertical)))
    (set-introspection-property root 'margin-bottom 10)
    (set-introspection-property root 'visible (state-value "controlKeyState"))
    (let ((decoration (with-introspection-box (decoration root gtk) :horizontal)))
      (set-introspection-property decoration 'margin-bottom 5)
      (let ((picture (make-introspection-picture
                      gtk (namestring (merge-pathnames
                                       "dots/Variant=Variant1.svg" *asset-dir*))
                      :content-fit :fill)))
        (set-introspection-property picture 'hexpand t)
        (append-introspection-children decoration picture)
        ;; Cycle the dotted decoration like the TSX's 1396 ms interval.
        (add-repeating-timeout
         1396
         (lambda ()
           (call-introspection-method
            picture 'set-filename
            (namestring (merge-pathnames
                         (format nil "dots/Variant=Variant~a.svg"
                                 (1+ (random 15)))
                         *asset-dir*)))))))
    (dolist (chunk (list (subseq *control-entries* 0 6)
                         (subseq *control-entries* 6 12)))
      (let ((row (with-introspection-box (row root gtk) :horizontal :spacing 3)))
        (gir:invoke (row 'add-css-class) "control-collection")
        (set-introspection-property row 'height-request 70)
        (set-introspection-property row 'homogeneous t)
        (dolist (entry chunk)
          (make-control-cell row entry (zerop (random 2))))))
    root))
