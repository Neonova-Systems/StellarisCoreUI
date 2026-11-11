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
(load (merge-pathnames "card-kit.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (adw "Adw" "1")
  (gio "Gio" "2.0")
  (glib "GLib" "2.0"))

(defparameter *home-dir* (user-homedir-pathname))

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

(defun make-card-body (card window)
  (progn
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
                  (append-introspection-children blocks label)))))))))

;;;; --- application --------------------------------------------------------

(define-introspection-application
    (main gtk "org.example.system-card"
     :title "System card — SBCL + GTK4"
     :width 900 :height 420
     :css-file *style-path*)
    (application window)
  (load-introspection-css-data ((gir:invoke (window 'get-display))
                                *panel-active-css* gtk))
  (make-card window "SYSTEM" #'make-card-body)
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
