;;;; context-menu.lisp --- the pointer context menu.
;;;;
;;;; Port of window/ContextMenu.tsx. The menu is a layer window listing
;;;; commands at the pointer; clicking one runs it and closes the menu.
;;;;
;;;; Run: sbcl --load lisp/context-menu.lisp -- <menu-name>
;;;;
;;;; MENU-NAME selects one of the command lists below. The AGS version keeps
;;;; each list in its own file under window/context-menu/; here they are one
;;;; table, since the lists are data rather than code.

(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))
(ql:quickload '(:cl-gobject-introspection :uiop) :silent t)
(load (or (uiop:getenv "DSL_KIT_LOAD")
          "/usr/local/lib/domain-specific-language-lisp/load.lisp"))
(use-package :dsl-kit)
(load (merge-pathnames "state.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "card-kit.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "layer.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gtk "Gtk" "4.0"))

(defparameter *style-path*
  (merge-pathnames "context-menu-style.css"
                   (or *load-truename* *default-pathname-defaults*)))

(defun command (name command &key description keybind synchronous)
  (make-menu-command :name name :command command
                     :description (or description "")
                     :keybind (or keybind "")
                     :synchronous synchronous))

(defparameter *menus*
  (list
   (cons "desktop-menu"
         (list (command "CHANGE WALLPAPER" "ags request 'open wallpaper selector'")
               (command "TERMINAL" "kitty")
               (command "FILE MANAGER" "yazi")))
   (cons "power-menu"
         (list (command "LOCKSCREEN" "zsh -ic 'lock-screen && sleep 1'"
                        :synchronous t)
               (command "SUSPEND" "systemctl suspend")
               (command "REBOOT" "systemctl reboot")
               (command "SHUTDOWN" "systemctl poweroff")))
   (cons "battery-info"
         (list (command "UPOWER REPORT" "kitty upower -i $(upower -e | grep BAT)")))
   (cons "filesystem-info"
         (list (command "MOUNTS" "kitty findmnt")
               (command "BLOCK DEVICES" "kitty lsblk -a --list")))
   (cons "hardware-info"
         (list (command "CPU" "kitty lscpu")
               (command "GPU" "kitty glxinfo -B")))
   (cons "music-player"
         (list (command "PAVUCONTROL" "pavucontrol")))
   (cons "ratio-preset-selection"
         (list (command "1:1" "hyprctl dispatch resizeactive exact 50% 50%")
               (command "4:3" "hyprctl dispatch resizeactive exact 64% 48%")
               (command "16:9" "hyprctl dispatch resizeactive exact 64% 36%")
               (command "21:9" "hyprctl dispatch resizeactive exact 70% 30%")))
   (cons "notifications"
         (list (command "CLEAR ALL" "ags request 'clear notifications'"))))
  "Menu name to command list.")

(defun menu-commands (menu-name)
  (or (cdr (assoc menu-name *menus* :test #'string=))
      (error "No context menu named ~a" menu-name)))

(defun menu-name-from-arguments ()
  "The first --load argument after sbcl's own, defaulting to desktop-menu."
  (let ((arguments (uiop:command-line-arguments)))
    (or (first arguments) "desktop-menu")))

(run-layer-application
 "org.example.context-menu"
 (lambda (application)
   (make-context-menu application (menu-commands (menu-name-from-arguments))))
 :css-file *style-path*)
