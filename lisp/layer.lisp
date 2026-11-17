;;;; layer.lisp --- standalone layer windows for the Lisp cards.
;;;;
;;;; Ports window/ContextMenu.tsx, window/hyprland-control.tsx and the two
;;;; on-screen displays. These are separate processes that appear above the
;;;; desktop, not children of the dashboard.
;;;;
;;;; A window file loads support.lisp, state.lisp, card-kit.lisp, then this.

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (gdk "Gdk" "4.0")
  (gio "Gio" "2.0")
  (glib "GLib" "2.0")
  (hyprland "AstalHyprland" "0.1"))

;;;; --- the Astal layer-shell shim -----------------------------------------
;;;
;;; Astal.Window reads its construct properties inside its constructor, and
;;; cl-gobject-introspection cannot pass construct properties. astal-shim.c
;;; does the g_object_new and links against libastal-4, which also registers
;;; the Astal GTypes that g_type_from_name otherwise cannot find.

(defparameter *shim-path*
  (merge-pathnames "libastal-shim.so"
                   (or *load-truename* *default-pathname-defaults*)))

(cffi:load-foreign-library *shim-path*)

(cffi:defcfun ("astal_shim_application_new" shim-application-new) :pointer
  (application-id :string))
(cffi:defcfun ("astal_shim_window_new" shim-window-new) :pointer
  (application :pointer) (namespace :string)
  (layer :int) (anchor :int) (exclusivity :int) (keymode :int)
  (default-width :int) (default-height :int))
(cffi:defcfun ("astal_shim_set_child" shim-set-child) :void
  (window :pointer) (child :pointer))
(cffi:defcfun ("astal_shim_window_show" shim-window-show) :void
  (window :pointer))
(cffi:defcfun ("astal_shim_application_run" shim-application-run) :void
  (application :pointer))
(cffi:defcfun ("astal_shim_application_quit" shim-application-quit) :void
  (application :pointer))
(cffi:defcfun ("astal_shim_connect_activate" shim-connect-activate) :void
  (application :pointer) (callback :pointer) (data :pointer))
(cffi:defcfun ("astal_shim_load_css" shim-load-css) :int (path :string))
(cffi:defcfun ("astal_shim_on_map" shim-on-map) :void
  (window :pointer) (callback :pointer) (data :pointer))

;; The window is a raw pointer, so ask GTK directly rather than through GIR.
(cffi:defcfun ("gtk_widget_get_width" widget-width) :int (widget :pointer))
(cffi:defcfun ("gtk_widget_get_height" widget-height) :int (widget :pointer))
(cffi:defcfun ("gtk_window_destroy" window-destroy) :void (window :pointer))

(defparameter *hyprland* (gir:invoke (hyprland 'get-default))
  "The AstalHyprland singleton.")

(defvar *context-close-poll* nil
  "Starts the pointer-leave poll once the menu is mapped.")

(cffi:defcallback context-map :void ((window :pointer) (data :pointer))
  (declare (ignore window data))
  (when *context-close-poll*
    (funcall *context-close-poll*)))

(defparameter *window-handles* (make-hash-table :test #'equal)
  "Named callbacks a window wants to expose, such as its close function.")

(defvar *layer-application* nil
  "The Astal application the current layer window belongs to.")
(defvar *layer-builder* nil
  "Called with the application on activate, returns the window pointer.")
(defvar *layer-quit-after* nil
  "Milliseconds after which the application quits, or NIL.")
(defvar *layer-css-file* nil
  "Stylesheet loaded inside activate, or NIL.")

;;;; --- hyprland helpers ---------------------------------------------------

(defun focused-workspace ()
  (read-introspection-property *hyprland* 'focused-workspace nil))

(defun focused-client ()
  (read-introspection-property *hyprland* 'focused-client nil))

(defun focused-monitor ()
  (read-introspection-property *hyprland* 'focused-monitor nil))

(defun cursor-position ()
  "Return (values x y) for the pointer, or NIL when Hyprland has no answer.

AstalHyprland returns the position as a boxed struct, which the binding cannot
read field-by-field, so ask hyprctl instead."
  (let* ((output (run-command-raw "hyprctl cursorpos 2>/dev/null"))
         (comma (and output (position #\, output))))
    (when comma
      (values (parse-integer output :end comma :junk-allowed t)
              (parse-integer output :start (1+ comma) :junk-allowed t)))))

(defun workspace-id (workspace)
  (read-introspection-property workspace 'id 0))

(defun workspace-name (workspace)
  (princ-to-string (read-introspection-property workspace 'name "")))

(defun workspace-client-count (workspace)
  "How many windows the workspace holds.

AstalHyprland exposes clients as a GList, which the binding returns as a
foreign pointer rather than a sequence, so the count comes from the list
length function."
  ;; The workspace's client getter returns a foreign GList pointer, not a Lisp
  ;; sequence. hyprctl reports the window count for the active workspace.
  (declare (ignore workspace))
  (let* ((output (run-command-raw "hyprctl activeworkspace -j 2>/dev/null"))
         (parsed (and output (handler-case (json-read-string output)
                               (error () nil))))
         (windows (and (hash-table-p parsed) (gethash "windows" parsed))))
    (if (integerp windows) windows 0)))

(defun workspace-fullscreen-p (workspace)
  (read-introspection-property workspace 'has-fullscreen nil))

(defun focus-workspace-by-id (id)
  (let ((workspace (gir:invoke (*hyprland* 'get-workspace) id)))
    (when workspace
      (call-introspection-method workspace 'focus))))

;;;; --- a layer window -----------------------------------------------------

(defparameter *anchor-none* 1)
(defparameter *anchor-top* 2)
(defparameter *anchor-right* 4)
(defparameter *anchor-left* 8)
(defparameter *anchor-bottom* 16)

(defparameter *layer-background* 0)
(defparameter *layer-bottom* 1)
(defparameter *layer-top* 2)
(defparameter *layer-overlay* 3)

(defparameter *keymode-none* 0)
(defparameter *keymode-exclusive* 1)
(defparameter *keymode-on-demand* 2)

(defparameter *exclusivity-ignore* 0)
(defparameter *exclusivity-normal* 1)
(defparameter *exclusivity-exclusive* 2)

(cffi:defcfun ("astal_shim_set_margins" shim-set-margins) :void
  (window :pointer) (top :int) (bottom :int) (left :int) (right :int))

(defun make-layer-window (application
                          &key (name nil) (namespace "layer")
                            width height
                            (layer *layer-top*)
                            (anchor (logior *anchor-top*))
                            (keymode *keymode-none*)
                            (exclusivity *exclusivity-ignore*)
                            margin-top margin-bottom margin-left margin-right)
  "An Astal layer-shell window built by the shim.

LAYER is one of *LAYER-*. ANCHOR is an OR of the *ANCHOR-* bits. KEYMODE is
one of *KEYMODE-*. The result is a raw GObject pointer; use SHIM-SET-CHILD
and SHIM-WINDOW-SHOW on it."
  (declare (ignore name))
  (let ((window (shim-window-new application namespace layer anchor
                                 exclusivity keymode
                                 (or width 0) (or height 0))))
    (when (or margin-top margin-bottom margin-left margin-right)
      (shim-set-margins window (or margin-top 0) (or margin-bottom 0)
                        (or margin-left 0) (or margin-right 0)))
    window))

;;;; --- context menu -------------------------------------------------------

(defstruct menu-command
  name
  (description "")
  (command "")
  (keybind "")
  (synchronous nil))

(defun run-menu-command (command &key (window nil))
  "Run COMMAND, then close the menu window and quit the application."
  (if (menu-command-synchronous command)
      (run-command-raw (menu-command-command command))
      (sb-thread:make-thread
       (lambda () (run-command-raw (menu-command-command command)))))
  (when window
    (window-destroy window))
  nil)

(defun make-context-menu (application commands
                          &key (width 300) (on-close nil))
  "A window listing COMMANDS at the pointer, the shape of ContextMenu.tsx.

Each command is a MENU-COMMAND. Clicking one runs it and closes the window.
A 30 ms poll closes the window when the pointer leaves it, as the TSX does."
  (multiple-value-bind (cursor-x cursor-y) (cursor-position)
    (let* ((monitor (focused-monitor))
           (monitor-x (if monitor (read-introspection-property monitor 'x 0) 0))
           (monitor-y (if monitor (read-introspection-property monitor 'y 0) 0))
           (monitor-width (if monitor
                              (read-introspection-property monitor 'width 0) 0))
           (monitor-height (if monitor
                               (read-introspection-property monitor 'height 0) 0))
           (flip-right (>= (or cursor-x 0) (- (+ monitor-x monitor-width) width)))
           (flip-bottom (>= (or cursor-y 0)
                            (- (+ monitor-y monitor-height) 220)))
           (margin-x (max 0 (- (or cursor-x 0) monitor-x)))
           (margin-y (max 0 (- (or cursor-y 0) monitor-y)))
           (menu-height (+ 16 (* 46 (max 1 (length commands)))))
           (window (make-layer-window application
                                      :name "context-menu"
                                      :namespace "context-menu"
                                      :width width
                                      :height menu-height
                                      :keymode *keymode-on-demand*
                                      :anchor (logior (if flip-right
                                                          *anchor-right*
                                                          *anchor-left*)
                                                      (if flip-bottom
                                                          *anchor-bottom*
                                                          *anchor-top*))
                                      :margin-left (unless flip-right margin-x)
                                      :margin-top (unless flip-bottom margin-y)
                                      :margin-right (when flip-right
                                                      (max 0 (- (+ monitor-x
                                                                   monitor-width)
                                                                (or cursor-x 0))))
                                      :margin-bottom (when flip-bottom
                                                       (max 0 (- (+ monitor-y
                                                                    monitor-height)
                                                                 (or cursor-y 0))))))
           (menu (with-introspection-box (menu nil gtk)
                   :vertical :css-class "context-menu" :attach nil))
           (contents (with-introspection-box (contents menu gtk)
                       :vertical :spacing 7 :css-class "contents"))
           (close (lambda ()
                    (window-destroy window)
                    (when on-close (funcall on-close)))))
      (shim-set-child window (gir::this-of menu))
      (gir:invoke (menu 'add-css-class) "shadow-sm")
      (gir:invoke (menu 'add-css-class) "m-1")
      (gir:invoke (contents 'add-css-class) "p-2")
      (set-introspection-property contents 'hexpand t)
      (dolist (command commands)
        (let ((button (gir:invoke (gtk "Button" 'new)))
              (entry (gir:invoke (gtk "Box" 'new)
                                 (gir:nget gtk "Orientation" :vertical) 3)))
          (gir:invoke (entry 'add-css-class) "entry")
          (set-introspection-property entry 'halign (gir:nget gtk "Align" :fill))
          (let ((title-row (with-introspection-box (title-row entry gtk)
                              :horizontal)))
            (let ((title (with-introspection-label (title gtk
                                                        (menu-command-name command))
                           :halign :start)))
              (gir:invoke (title 'add-css-class) "title")
              (set-introspection-property title 'hexpand t)
              (append-introspection-children title-row title))
            (when (plusp (length (menu-command-keybind command)))
              (let ((keybind (with-introspection-label
                                 (keybind gtk (menu-command-keybind command))
                               :halign :start)))
                (gir:invoke (keybind 'add-css-class) "keybind")
                (append-introspection-children title-row keybind))))
          (when (plusp (length (menu-command-description command)))
            (make-entry entry "DESC" (menu-command-description command)
                        :orientation :horizontal))
          (call-introspection-method button 'set-child entry)
          (connect-introspection-signal
           button "clicked"
           (lambda (&rest arguments)
             (declare (ignore arguments))
             (run-menu-command command :window window)
             (funcall close)))
          (call-introspection-method contents 'append button)))
      ;; Close when the pointer leaves the menu. The poll starts on map,
      ;; because before layout the window reports zero height and every
      ;; pointer position looks outside.
      (when (and cursor-x cursor-y)
        (setf *context-close-poll*
              (lambda ()
                (add-repeating-timeout
                 30
                 (lambda ()
                   (multiple-value-bind (now-x now-y) (cursor-position)
                     (when (and now-x now-y)
                       (let* ((window-width (widget-width window))
                              (window-height (widget-height window))
                              (start-x (if flip-right
                                           (- (or cursor-x 0) width)
                                           (or cursor-x 0)))
                              (start-y (if flip-bottom
                                           (- (or cursor-y 0) window-height)
                                           (or cursor-y 0)))
                              (slack 15))
                         (when (or (< now-x (- start-x slack))
                                   (> now-x (+ start-x window-width slack))
                                   (< now-y (- start-y slack))
                                   (> now-y (+ start-y window-height slack)))
                           (funcall close)))))))))
        (shim-on-map window (cffi:callback context-map) (cffi:null-pointer)))
      (setf (gethash "context-menu-close" *window-handles*) close)
      window)))

;;;; --- osd ----------------------------------------------------------------

(defun make-workspace-osd (application &key (previous-workspace-id "0"))
  "The workspace on-screen display, the shape of workspace-info.tsx."
  (let* ((workspace (focused-workspace))
         (monitor (focused-monitor))
         (fullscreen (and workspace (workspace-fullscreen-p workspace)))
         (window (make-layer-window
                  application
                  :name "workspace-info-osd"
                  :namespace "workspace-info-osd"
                  :width 256 :height 66
                  :layer (if fullscreen *layer-overlay* *layer-top*)
                  :anchor *anchor-top*))
         (root (with-introspection-box (root nil gtk)
                 :horizontal :css-class "onscreen-display" :attach nil))
         (overlay (gir:invoke (gtk "Overlay" 'new))))
    (shim-set-child window (gir::this-of root))
    (set-introspection-property root 'vexpand t)
    (set-introspection-property root 'valign (gir:nget gtk "Align" :fill))
    (append-introspection-children root overlay)
    ;; The chamfered plate behind the text.
    (let ((area (gir:invoke (gtk "DrawingArea" 'new))))
      (set-introspection-property area 'halign (gir:nget gtk "Align" :fill))
      (set-introspection-property area 'valign (gir:nget gtk "Align" :fill))
      (set-introspection-property area 'hexpand t)
      (gir:invoke (area 'set-draw-func)
                  (cffi:callback draw-chamfer)
                  (make-trampoline
                   (lambda (cr width height)
                     (draw-chamfered-background
                      cr width height
                      :notch-size 20
                      :notches '(:bottom-left :bottom-right)
                      :background (if fullscreen
                                      '(0.018d0 0.027d0 0.075d0 1.0d0)
                                      '(0.027d0 0.043d0 0.122d0 1.0d0))
                      :border '(0.039d0 0.063d0 0.18d0 1.0d0)
                      :border-size (if fullscreen 3 1))))
                  (cffi:callback destroy-nothing))
      (call-introspection-method overlay 'set-child area))
    (let ((contents (with-introspection-box (contents overlay gtk)
                      :horizontal :css-class "contents" :attach nil)))
      (add-introspection-overlay-child overlay contents)
      (let ((centre (with-introspection-box (centre contents gtk)
                      :horizontal :spacing 5)))
        (set-introspection-property centre 'halign (gir:nget gtk "Align" :center))
        (set-introspection-property centre 'valign (gir:nget gtk "Align" :center))
        (set-introspection-property centre 'margin-top 5)
        (let ((id-row (with-introspection-box (id-row centre gtk) :horizontal
                        :spacing 3)))
          (let ((previous (with-introspection-label
                              (previous gtk previous-workspace-id) :halign :start))
                (current (with-introspection-label
                             (current gtk (princ-to-string
                                           (workspace-id workspace)))
                           :halign :start)))
            (gir:invoke (previous 'add-css-class) "prev-id")
            (gir:invoke (current 'add-css-class) "id")
            (append-introspection-children id-row previous current)))
        (let ((labels (with-introspection-box (labels centre gtk) :vertical)))
          (set-introspection-property labels 'valign
                                      (gir:nget gtk "Align" :center))
          (append-introspection-children
           labels
           (with-introspection-label
               (line-1 gtk (format nil "WORKSPACE [~a] IN USE"
                                   (workspace-name workspace)))
             :halign :start)
           (with-introspection-label
               (line-2 gtk (format nil "~a CLIENTS"
                                   (workspace-client-count workspace)))
             :halign :start))))
      (when monitor
        (let ((label (with-introspection-label
                         (monitor-label gtk
                                        (format nil "~a ~ax~a@~,1fHz"
                                                (princ-to-string
                                                 (read-introspection-property
                                                  monitor 'name ""))
                                                (read-introspection-property
                                                 monitor 'width 0)
                                                (read-introspection-property
                                                 monitor 'height 0)
                                                (read-introspection-property
                                                 monitor 'refresh-rate 0.0d0)))
                       :halign :center)))
          (set-introspection-property label 'valign (gir:nget gtk "Align" :start))
          (set-introspection-property label 'margin-top 3)
          (gir:invoke (label 'add-css-class) "monitor")
          (add-introspection-overlay-child overlay label))))
    ;; Left click dismisses, right click returns to the previous workspace.
    (let ((click (gir:invoke (gtk "GestureClick" 'new))))
      (set-introspection-property click 'button 1)
      (connect-introspection-signal
       click "pressed"
       (lambda (&rest arguments)
         (declare (ignore arguments))
         (setf (gethash "osd-quit" *window-handles*) t)))
      (gir:invoke (root 'add-controller) click))
    (let ((right (gir:invoke (gtk "GestureClick" 'new))))
      (set-introspection-property right 'button 3)
      (connect-introspection-signal
       right "pressed"
       (lambda (&rest arguments)
         (declare (ignore arguments))
         (focus-workspace-by-id (parse-integer previous-workspace-id
                                               :junk-allowed t))
         (setf (gethash "osd-quit" *window-handles*) t)))
      (gir:invoke (root 'add-controller) right))
    window))

;;;; --- resizing osd -------------------------------------------------------

(defparameter *ratio-presets*
  '(("1:1" . 1.0d0) ("4:3" . 1.3333d0) ("5:4" . 1.25d0)
    ("3:2" . 1.5d0) ("16:10" . 1.6d0) ("16:9" . 1.7778d0)
    ("21:9" . 2.3333d0) ("32:9" . 3.5556d0))
  "Aspect presets used to label a window's shape.")

(defun closest-ratio-label (width height)
  "The preset whose ratio is nearest WIDTH/HEIGHT, or \"N/A\"."
  (if (or (zerop width) (zerop height))
      "N/A"
      (let* ((ratio (/ (float (abs width)) (float (abs height))))
             (best (first *ratio-presets*))
             (best-delta (abs (- ratio (cdr best)))))
        (dolist (preset (rest *ratio-presets*))
          (let ((delta (abs (- ratio (cdr preset)))))
            (when (< delta best-delta)
              (setf best preset best-delta delta))))
        (car best))))

(defun make-resizing-osd (application)
  "The window-size display, the shape of resizing-osd.tsx, placed at the
focused client's centre."
  (let* ((client (focused-client))
         (client-x (if client (read-introspection-property client 'x 0) 0))
         (client-y (if client (read-introspection-property client 'y 0) 0))
         (client-width (if client (read-introspection-property client 'width 0) 0))
         (client-height (if client
                             (read-introspection-property client 'height 0) 0))
         (osd-width 120)
         (osd-height 60)
         (window (make-layer-window
                  application
                  :name "resizing-osd"
                  :namespace "resizing-osd"
                  :width osd-width :height osd-height
                  :anchor (logior *anchor-left* *anchor-top*)
                  :margin-top (round (+ client-y (/ client-height 2)
                                        (- (/ osd-height 2))))
                  :margin-left (round (+ client-x (/ client-width 2)
                                         (- (/ osd-width 2))))))
         (root (with-introspection-box (root nil gtk)
                 :vertical :spacing 3 :css-class "onscreen-display"
                 :attach nil)))
    (shim-set-child window (gir::this-of root))
    (gir:invoke (root 'add-css-class) "with-bg")
    (gir:invoke (root 'add-css-class) "entry")
    (set-introspection-property root 'vexpand t)
    (set-introspection-property root 'valign (gir:nget gtk "Align" :fill))
    (append-introspection-children root (with-introspection-box (top root gtk) :horizontal))
    (make-entry root "SIZE" (format nil "~ax~a" client-width client-height)
                :orientation :horizontal)
    (make-entry root "POSITION" (format nil "~a, ~a" client-x client-y)
                :orientation :horizontal)
    (make-entry root "RATIO" (closest-ratio-label client-width client-height)
                :orientation :horizontal)
    (append-introspection-children root (with-introspection-box (bottom root gtk) :horizontal))
    (let ((click (gir:invoke (gtk "GestureClick" 'new))))
      (connect-introspection-signal
       click "pressed"
       (lambda (&rest arguments)
         (declare (ignore arguments))
         (setf (gethash "osd-quit" *window-handles*) t)))
      (gir:invoke (root 'add-controller) click))
    window))

;;;; --- a standalone application -------------------------------------------

(cffi:defcallback layer-map :void ((window :pointer) (data :pointer))
  (declare (ignore window data))
  ;; The surface is on screen now, so start the visible-time countdown.
  (when *layer-quit-after*
    (add-timeout *layer-quit-after*
                 (lambda () (shim-application-quit *layer-application*)))))

(cffi:defcallback layer-activate :void ((application :pointer) (data :pointer))
  (declare (ignore data))
  ;; The stylesheet loads here, after startup. Loading it before
  ;; g_application_run leaves Astal unable to create a layer surface.
  (when *layer-css-file*
    (shim-load-css *layer-css-file*))
  (let ((window (funcall *layer-builder* application)))
    (shim-on-map window (cffi:callback layer-map) (cffi:null-pointer))
    (shim-window-show window)))

(defun run-layer-application (application-id build &key (quit-after-ms nil)
                                                        (css-file nil))
  "Start an Astal application, call BUILD on activate, and run.

QUIT-AFTER-MS quits the application, which is how the OSDs vanish without a
key press. The window is built inside activate so GTK has emitted startup."
  (gir:invoke (gtk 'init))
  (setf *layer-css-file* (and css-file (namestring css-file)))
  (setf *layer-application* (shim-application-new application-id))
  (setf *layer-builder* build)
  (setf *layer-quit-after* quit-after-ms)
  (shim-connect-activate *layer-application* (cffi:callback layer-activate)
                         (cffi:null-pointer))
  (shim-application-run *layer-application*))
