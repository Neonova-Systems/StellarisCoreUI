;;;; System card pilot: AGS `card/data-stream/system-info.tsx` rendered from
;;;; SBCL with GTK4 through GObject Introspection.
;;;;
;;;; Additive migration: the AGS card is untouched. Rollback is
;;;; `git rm lisp/system-window.lisp`.
;;;;
;;;; Run: sbcl --load lisp/system-window.lisp
;;;; CSS: sass --no-source-map style.scss lisp/style.css

(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))
(ql:quickload '(:cl-gobject-introspection :uiop) :silent t)
(load (or (uiop:getenv "DSL_KIT_LOAD")
          "/usr/local/lib/domain-specific-language-lisp/load.lisp"))
(use-package :dsl-kit)

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (adw "Adw" "1")
  (gio "Gio" "2.0")
  (glib "GLib" "2.0"))

(defparameter *asset-dir*
  (merge-pathnames #P"../assets/"
                   (or *load-truename* *default-pathname-defaults*)))

(defparameter *style-path*
  (merge-pathnames "style.css"
                   (make-pathname :name nil :type nil
                                  :defaults *load-truename*)))

(defparameter *home-dir* (user-homedir-pathname))

;;;; --- cairo --------------------------------------------------------------

(cffi:load-foreign-library "libcairo.so.2")

(cffi:defcfun ("cairo_set_source_rgba" cairo-set-source-rgba) :void
  (cr :pointer) (red :double) (green :double) (blue :double) (alpha :double))
(cffi:defcfun ("cairo_set_line_width" cairo-set-line-width) :void
  (cr :pointer) (width :double))
(cffi:defcfun ("cairo_move_to" cairo-move-to) :void
  (cr :pointer) (x :double) (y :double))
(cffi:defcfun ("cairo_line_to" cairo-line-to) :void
  (cr :pointer) (x :double) (y :double))
(cffi:defcfun ("cairo_close_path" cairo-close-path) :void (cr :pointer))
(cffi:defcfun ("cairo_fill_preserve" cairo-fill-preserve) :void (cr :pointer))
(cffi:defcfun ("cairo_stroke" cairo-stroke) :void (cr :pointer))

(cffi:defcfun ("g_type_from_name" g-type-from-name) :size (name :string))

;;;; --- shell data ---------------------------------------------------------

(defun run-command-raw (command)
  "Run COMMAND through dash and return its trimmed output, or \"-\"."
  (handler-case
      (string-trim '(#\Space #\Tab #\Newline)
                   (uiop:run-program (list "dash" "-c" command)
                                     :output :string
                                     :ignore-error-status t))
    (error () "-")))

(defun run-command (command)
  "Run COMMAND and return its output uppercased, or \"-\"."
  (string-upcase (run-command-raw command)))

;;;; --- async plumbing -----------------------------------------------------

(cffi:defcallback idle-callback :boolean ((data :pointer))
  (funcall (gir:trampoline-get-function data))
  nil)

(cffi:defcallback destroy-nothing :void ((data :pointer))
  (declare (ignore data)))

(defun add-idle (function)
  (gir:invoke (glib 'idle-add) 0
              (cffi:callback idle-callback)
              (gir:make-trampoline function)
              (cffi:callback destroy-nothing)))

(defun run-command-async (command callback)
  "Run COMMAND on a thread, then call CALLBACK with its output on the main loop."
  (sb-thread:make-thread
   (lambda ()
     (let ((output (run-command-raw command)))
       (add-idle (lambda () (funcall callback output)))))))

(cffi:defcallback timeout-callback :boolean ((data :pointer))
  (funcall (gir:trampoline-get-function data))
  t)

(defun add-repeating-timeout (interval-ms function)
  (gir:invoke (glib 'timeout-add) 0 interval-ms
              (cffi:callback timeout-callback)
              (gir:make-trampoline function)
              (cffi:callback destroy-nothing)))

;;;; --- chamfered drawing --------------------------------------------------

(defun draw-chamfered-background (cr width height notch-size
                                  red green blue alpha
                                  border-red border-green border-blue border-alpha
                                  border-size)
  "A rectangle with the top-right corner cut, like draw-function.tsx."
  (let ((w (float width 1.0d0))
        (h (float height 1.0d0))
        (size (float notch-size 1.0d0)))
    (cairo-move-to cr 0.0d0 0.0d0)
    (cairo-line-to cr (- w size) 0.0d0)
    (cairo-line-to cr w size)
    (cairo-line-to cr w h)
    (cairo-line-to cr 0.0d0 h)
    (cairo-close-path cr)
    (cairo-set-source-rgba cr red green blue alpha)
    (cairo-fill-preserve cr)
    (cairo-set-source-rgba cr border-red border-green border-blue border-alpha)
    (cairo-set-line-width cr (float border-size 1.0d0))
    (cairo-stroke cr)))

(cffi:defcallback draw-chamfer :void
    ((area :pointer) (cr :pointer) (width :int) (height :int) (data :pointer))
  (declare (ignore area))
  (let ((drawer (gir:trampoline-get-function data)))
    (funcall drawer cr width height)))

;;;; --- widgets ------------------------------------------------------------

(defparameter *value-labels* (make-hash-table :test #'equal)
  "Entry name to value label, so a refresh can find it again.")

(defun make-entry (parent entry-name entry-value
                   &key important copyable children)
  "NAME: over VALUE, the shape of helper/create-entry-content.tsx.

CHILDREN are extra widgets placed beside the value, such as the refresh
button on AVAILABLE UPGRADE. The value label is registered in
*VALUE-LABELS* under ENTRY-NAME."
  (let ((row (with-introspection-box (row parent gtk) :vertical :spacing 1)))
    (let ((name-row (with-introspection-box (name-row row gtk)
                      :horizontal :spacing 2)))
      (set-introspection-property name-row 'halign (gir:nget gtk "Align" :start))
      (when important
        (append-introspection-children
         name-row
         (make-introspection-image gtk
                                   (namestring (merge-pathnames
                                                "ornament/ornament5.svg"
                                                *asset-dir*))
                                   :pixel-size 9
                                   :css-class "filter-bright")))
      (append-introspection-children
       name-row
       (with-introspection-label (name-label gtk (format nil "~a:" entry-name))
         :halign :start
         :css-classes '("alt-start-animation"))))
    (let ((value-row (with-introspection-box (value-row row gtk)
                       :horizontal :spacing 4)))
      (set-introspection-property value-row 'halign (gir:nget gtk "Align" :start))
      (let ((value-label
              (with-introspection-label (value-label gtk (or entry-value ""))
                :halign :start
                :css-classes (if copyable
                                 '("value" "start-animation" "copyable")
                                 '("value" "start-animation")))))
        (set-introspection-property value-label 'hexpand t)
        (setf (gethash entry-name *value-labels*) value-label)
        (when copyable
          (let ((gesture (gir:invoke (gtk "GestureClick" 'new))))
            (connect-introspection-signal
             gesture "pressed"
             (lambda (&rest arguments)
               (declare (ignore arguments))
               (let* ((display (gir:invoke (gtk "Display" 'get-default)))
                      (clipboard (gir:invoke (display 'get-clipboard))))
                 (gir:invoke (clipboard 'set-text) (or entry-value "")))))
            (gir:invoke (value-label 'add-controller) gesture)))
        (append-introspection-children value-row value-label)
        (dolist (child children)
          (append-introspection-children value-row child))))
    row))

(defun make-entry-column (parent pair-list)
  (let ((column (with-introspection-box (column parent gtk)
                  :vertical :spacing 8 :css-class "entry")))
    (set-introspection-property column 'hexpand t)
    (set-introspection-property column 'halign (gir:nget gtk "Align" :fill))
    (dolist (pair pair-list)
      (make-entry column (car pair) (cdr pair)))
    column))

(defun make-panel (parent)
  (let ((panel (with-introspection-box (panel parent gtk)
                 :horizontal :css-class "panel")))
    (let ((indicator (with-introspection-box (indicator panel gtk) :horizontal)))
      (set-introspection-property indicator 'width-request 5)
      (gir:invoke (indicator 'add-css-class) "panel-active"))
    (let ((overlay (with-introspection-box (overlay panel gtk) :horizontal)))
      (let ((content (with-introspection-box (content overlay gtk)
                       :horizontal :spacing 5 :css-class "content")))
        (append-introspection-children
         content
         (make-introspection-image gtk
                                   (namestring (merge-pathnames
                                                "decoration.svg" *asset-dir*))
                                   :pixel-size 16)
         (with-introspection-label (title gtk "SYSTEM") :halign :start))
        (let ((spacer (with-introspection-box (spacer content gtk) :horizontal)))
          (set-introspection-property spacer 'hexpand t))))
    panel))

(defun make-utility-button (image-path &key (pixel-size 8) (notch-size 5)
                                         tooltip on-clicked)
  "A small chamfered icon button, the shape of create-utility-button.tsx."
  (let* ((button (gir:invoke (gtk "Button" 'new)))
         (overlay (gir:invoke (gtk "Overlay" 'new)))
         (area (gir:invoke (gtk "DrawingArea" 'new)))
         (image (make-introspection-image gtk image-path :pixel-size pixel-size)))
    (gir:invoke (button 'add-css-class) "clickable")
    (when tooltip
      (set-introspection-property button 'tooltip-text tooltip))
    (set-introspection-property area 'content-width (+ pixel-size 6))
    (set-introspection-property area 'content-height (+ pixel-size 6))
    (set-introspection-property area 'halign (gir:nget gtk "Align" :fill))
    (gir:invoke (area 'set-draw-func)
                (cffi:callback draw-chamfer)
                (gir:make-trampoline
                 (lambda (cr width height)
                   (draw-chamfered-background
                    cr width height notch-size
                    0.082d0 0.125d0 0.322d0 1.0d0
                    0.043d0 0.071d0 0.2d0 1.0d0
                    1.0d0)))
                (cffi:callback destroy-nothing))
    (call-introspection-method overlay 'set-child area)
    (let ((image-box (with-introspection-box (image-box overlay gtk)
                       :horizontal :attach nil)))
      (set-introspection-property image-box 'halign (gir:nget gtk "Align" :center))
      (set-introspection-property image-box 'valign (gir:nget gtk "Align" :center))
      (append-introspection-children image-box image)
      (add-introspection-overlay-child overlay image-box))
    (call-introspection-method button 'set-child overlay)
    (when on-clicked
      (connect-introspection-signal
       button "clicked"
       (lambda (&rest arguments)
         (declare (ignore arguments))
         (funcall on-clicked))))
    button))

;;;; --- profile picture ----------------------------------------------------

(cffi:defcallback file-dialog-callback :void
    ((source :pointer) (result :pointer) (data :pointer))
  (declare (ignore source))
  (let ((handler (gir:trampoline-get-function data)))
    (funcall handler result)))

(defun choose-profile-picture (parent)
  "Open a file chooser and copy the pick to ~/.face.icon."
  (let* ((dialog (gir:invoke (gtk "FileDialog" 'new)))
         (filter (gir:invoke (gtk "FileFilter" 'new)))
         (store (gir:invoke (gio "ListStore" 'new)
                            (g-type-from-name "GtkFileFilter"))))
    (gir:invoke (filter 'set-name) "Image Files")
    (dolist (mime '("image/png" "image/jpeg" "image/jpg" "image/gif"
                    "image/webp" "image/bmp" "image/svg+xml"))
      (gir:invoke (filter 'add-mime-type) mime))
    (gir:invoke (store 'append) filter)
    (gir:invoke (dialog 'set-filters) store)
    (gir:invoke (dialog 'set-default-filter) filter)
    (gir:invoke
     (dialog 'open) parent (cffi:null-pointer)
     (cffi:callback file-dialog-callback)
     (gir:make-trampoline
      (lambda (result)
        (handler-case
            (let* ((file (gir:invoke (dialog 'open-finish) result))
                   (path (gir:invoke (file 'get-path))))
              (when path
                (run-command-async
                 (format nil "cp ~s ~s" path
                         (namestring (merge-pathnames ".face.icon" *home-dir*)))
                 (lambda (output) (declare (ignore output))))))
          (error () nil)))))))

(defun make-profile-picture (parent window)
  (let ((button (gir:invoke (gtk "Button" 'new)))
        (image (make-introspection-image
                gtk (namestring (merge-pathnames ".face.icon" *home-dir*))
                :pixel-size 33 :css-class "profile-picture")))
    (set-introspection-property button 'tooltip-text
                                "Click to change your profile picture")
    (call-introspection-method button 'set-child image)
    (connect-introspection-signal
     button "clicked"
     (lambda (&rest arguments)
       (declare (ignore arguments))
       (choose-profile-picture window)))
    (append-introspection-children parent button)
    button))

;;;; --- data columns -------------------------------------------------------

(defun field-pairs ()
  `(("USER & HOSTNAME" . ,(run-command "{ whoami; hostname; } | paste -d '@' -s"))
    ("DEPENDENCY PACKAGE:" . ,(run-command "pacman -Qdq | wc -l"))
    ("KERNEL INFORMATION" . ,(run-command "uname -sr"))
    ("UNNEEDED PACKAGE" . ,(run-command "pacman -Qdt | wc -l"))
    ("TOTAL BOOT TIME" . ,(run-command "systemd-analyze | cut -d'=' -f2 | head -n1 | tr -d ' '"))))

(defun field-pairs-2 ()
  `(("CURRENT USER ID" . ,(run-command "id -u $(whoami)"))
    ("UPTIME" . ,(run-command "uptime -p | cut -d ' ' -f 2-"))
    ("BOOT TIME LOADER" . ,(run-command "systemd-analyze | cut -d'+' -f2 | head -n1 | cut -d' ' -f2"))))

(defun field-pairs-3 ()
  `(("PACKAGE INSTALLED" . ,(run-command "pacman -Qq | wc -l"))
    ("EXPLICITLY INSTALLED" . ,(run-command "pacman -Qeq | wc -l"))
    ("BOOT TIME USERSPACE" . ,(run-command "systemd-analyze | cut -d'+' -f4 | head -n1 | cut -d' ' -f2"))))

;;;; --- card ---------------------------------------------------------------

(defun refresh-upgrade-count ()
  (run-command-async
   "pacman -Quq | wc -l"
   (lambda (output)
     (let ((label (gethash "AVAILABLE UPGRADE" *value-labels*)))
       (when label
         (set-introspection-property label 'label output))))))

(defun check-system-updates ()
  "Run the update script, then re-read the upgrade count."
  (run-command-async
   (format nil "dash ~a" (namestring (merge-pathnames
                                      "../scripts/system-update.sh"
                                      (or *load-truename* *default-pathname-defaults*))))
   (lambda (output)
     (declare (ignore output))
     (refresh-upgrade-count))))

(defun make-card (window)
  (let ((card (with-introspection-box (card window gtk)
                :vertical :css-class "card" :attach :set-child)))
    (with-introspection-properties
        (card :margin-start 12 :margin-end 12
              :margin-top 12 :margin-bottom 12)
      (make-panel card)
      (let ((card-content (with-introspection-box (card-content card gtk)
                            :vertical :css-class "card-content")))
        (let ((content (with-introspection-box (content card-content gtk)
                         :horizontal :spacing 5 :css-class "content")))
          (set-introspection-property content 'hexpand nil)
          (set-introspection-property content 'halign (gir:nget gtk "Align" :fill))
          ;; Left column: profile picture and ornament.
          (let ((left (with-introspection-box (left content gtk) :vertical)))
            (make-profile-picture left window)
            (let ((clamp (make-introspection-clamp adw :maximum-size 33)))
              (let ((ornament (make-introspection-picture
                               gtk (namestring (merge-pathnames
                                                "ornament/ornament2.svg"
                                                *asset-dir*))
                               :content-fit :contain)))
                (set-introspection-property ornament 'can-shrink t)
                (call-introspection-method clamp 'set-child ornament))
              (append-introspection-children left clamp)))
          ;; Four entry columns.
          (let ((columns (with-introspection-box (columns content gtk) :horizontal)))
            (set-introspection-property columns 'hexpand t)
            (set-introspection-property columns 'halign (gir:nget gtk "Align" :fill))
            (make-entry-column columns (field-pairs))
            (make-entry-column columns (field-pairs-2))
            (make-entry-column columns (field-pairs-3))
            ;; AVAILABLE UPGRADE carries the refresh button.
            (let ((column-4 (with-introspection-box (column-4 columns gtk)
                              :vertical :spacing 8 :css-class "entry")))
              (set-introspection-property column-4 'hexpand t)
              (set-introspection-property column-4 'halign
                                          (gir:nget gtk "Align" :fill))
              (make-entry
               column-4 "AVAILABLE UPGRADE"
               (run-command "pacman -Quq | wc -l")
               :children
               (list (make-utility-button
                      (namestring (merge-pathnames
                                   "icon/tabler--refresh.svg" *asset-dir*))
                      :pixel-size 8
                      :tooltip "Check for system updates"
                      :on-clicked #'check-system-updates))))))
        ;; Extended content: journal and systemd blame.
        (let ((extended (with-introspection-box (extended card-content gtk)
                          :horizontal :css-class "extended-content")))
          (set-introspection-property extended 'hexpand nil)
          (set-introspection-property extended 'halign (gir:nget gtk "Align" :fill))
          (let ((scrolled (make-introspection-scrolled-window gtk
                              :min-width 100 :min-height 90)))
            (set-introspection-property scrolled 'hexpand t)
            (gir:invoke (scrolled 'add-css-class) "scrollbar")
            (gir:invoke (scrolled 'set-policy)
                        (gir:nget gtk "PolicyType" :always)
                        (gir:nget gtk "PolicyType" :external))
            (append-introspection-children extended scrolled)
            (let ((blocks (with-introspection-box (blocks scrolled gtk)
                            :horizontal :spacing 20 :attach :set-child)))
              (set-introspection-property blocks 'valign
                                          (gir:nget gtk "Align" :start))
              (dolist (command '("journalctl -b -o cat | head -n60"
                                 "systemd-analyze blame"))
                (let ((label (with-introspection-label
                                 (label gtk (run-command-raw command))
                               :halign :start)))
                  (set-introspection-property label 'valign
                                              (gir:nget gtk "Align" :start))
                  (append-introspection-children blocks label))))))))
    card))

;;;; --- application --------------------------------------------------------

(define-introspection-application
    (main gtk "org.example.system-card"
     :title "System card — SBCL + GTK4"
     :width 900 :height 420
     :css-file *style-path*)
    (application window)
  (load-introspection-css-data ((gir:invoke (window 'get-display))
                                ".panel-active { min-width: 5px; background-color: #3353F3; }"
                                gtk))
  (make-card window)
  (add-repeating-timeout
   60000
   (lambda ()
     (run-command-async
      "uptime -p | cut -d ' ' -f 2-"
      (lambda (output)
        (let ((label (gethash "UPTIME" *value-labels*)))
          (when label
            (set-introspection-property label 'label
                                        (string-upcase output)))))))))

(main)
