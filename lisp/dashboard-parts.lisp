;;;; dashboard-parts.lisp --- the remaining dashboard cards.
;;;;
;;;; Ports card/control-center.tsx, card/layer-information.tsx and
;;;; modules/trayer.tsx.

(load (merge-pathnames "state.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "card-kit.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "controls.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "audio-control.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "hyprland-control.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (gio "Gio" "2.0")
  (glib "GLib" "2.0"))

;;;; --- context menu -------------------------------------------------------

(defun open-context-menu (menu-name)
  "Launch the Lisp context menu in its own process."
  (run-command-async
   (format nil "sbcl --non-interactive --load ~a -- ~a"
           (namestring (merge-pathnames
                        "context-menu.lisp"
                        (or *load-truename* *default-pathname-defaults*)))
           menu-name)
   (lambda (output) (declare (ignore output)))))

;;;; --- control centre -----------------------------------------------------

(defun make-control-center (parent &key (on-toggle nil))
  "The control centre card: a panel over the five control widgets."
  (let ((card (with-introspection-box (card parent gtk)
                :vertical :css-class "card")))
    (set-introspection-property card 'vexpand nil)
    (let ((body (with-introspection-box (body card gtk)
                  :vertical :css-class "card-content")))
      (set-introspection-property body 'visible
                                  (state-value "ControlCenterVisible"))
      (let ((content (with-introspection-box (content body gtk) :vertical)))
        (set-introspection-property content 'hexpand t)
        (make-control-key content)
        (make-audio-control content)
        (make-hyprland-control content)
        (make-network-control content)
        (make-bluetooth-control content))
      (make-panel card "CONTROL CENTER"
                  :active nil
                  :tooltip "Right click to open context menu"
                  :on-clicked
                  (lambda ()
                    (let ((visible (toggle-state "ControlCenterVisible")))
                      (set-introspection-property body 'visible visible)
                      (when on-toggle (funcall on-toggle visible))))
                  :on-right-click
                  (lambda ()
                    (open-context-menu "control-center"))))
    card))

;;;; --- layer information --------------------------------------------------

(defparameter *layer-titles*
  '(("0" . "BACKGROUND") ("1" . "BOTTOM") ("2" . "TOP") ("3" . "OVERLAY")))

(defun hyprland-layers ()
  "Layer data for the focused monitor, as an alist of level to entries."
  (let* ((monitors-text (run-command-raw "hyprctl monitors -j 2>/dev/null"))
         (monitors (and monitors-text
                        (handler-case (json-read-string monitors-text)
                          (error () nil))))
         (focused (and (listp monitors)
                       (find-if (lambda (entry) (gethash "focused" entry))
                                monitors)))
         (name (and focused (gethash "name" focused)))
         (layers-text (run-command-raw "hyprctl layers -j 2>/dev/null"))
         (layers (and layers-text (handler-case (json-read-string layers-text)
                                    (error () nil))))
         (for-monitor (and name (hash-table-p layers) (gethash name layers)))
         (levels (and (hash-table-p for-monitor) (gethash "levels" for-monitor))))
    (when (hash-table-p levels)
      (mapcar (lambda (pair)
                (let ((entries (gethash (car pair) levels)))
                  (cons (car pair) (if (listp entries) entries '()))))
              *layer-titles*))))

(defun layer-entry-text (entry)
  (format nil "~a ~ax~a ~ax~a"
          (or (gethash "address" entry) "?")
          (or (gethash "w" entry) 0)
          (or (gethash "h" entry) 0)
          (or (gethash "x" entry) 0)
          (or (gethash "y" entry) 0)))

(defun make-layer-row (parent level title entries)
  "One layer level: a framed plate on the left, its entries on the right."
  (let ((row (with-introspection-box (row parent gtk)
               :horizontal :spacing 10)))
    (set-introspection-property row 'halign (gir:nget gtk "Align" :fill))
    (set-introspection-property row 'valign (gir:nget gtk "Align" :start))
    (let ((plate (with-introspection-box (plate row gtk)
                    :vertical :spacing 3)))
      (set-introspection-property plate 'width-request 245)
      (set-introspection-property plate 'margin-top 12)
      (set-introspection-property plate 'margin-bottom 11)
      (set-introspection-property plate 'halign (gir:nget gtk "Align" :fill))
      (set-introspection-property plate 'valign (gir:nget gtk "Align" :center))
      (dolist (text (list title
                          (format nil "LAYER ~2,'0d" (parse-integer level))
                          title))
        (let ((label (with-introspection-label (label gtk text) :halign :start)))
          (gir:invoke (label 'add-css-class)
                      (if (string= text title) "layer-title" "layer-number"))
          (append-introspection-children plate label))))
    (let ((names (with-introspection-box (names row gtk)
                    :vertical :spacing 5)))
      (set-introspection-property names 'hexpand t)
      (set-introspection-property names 'halign (gir:nget gtk "Align" :fill))
      (dolist (entry entries)
        (let ((namespace (with-introspection-label
                              (namespace gtk
                                         (string-upcase
                                          (or (gethash "namespace" entry) "?")))
                            :halign :start)))
          (gir:invoke (namespace 'add-css-class) "layer-namespace")
          (gir:invoke (namespace 'add-css-class) "text-uppercase")
          (append-introspection-children names namespace))
        (let ((detail (with-introspection-label
                           (detail gtk (layer-entry-text entry)) :halign :start)))
          (gir:invoke (detail 'add-css-class) "entry")
          (gir:invoke (detail 'add-css-class) "text-uppercase")
          (append-introspection-children names detail))))
    row))

(defun make-layer-information (parent)
  "The layer-information card, rebuilt from hyprctl every two seconds."
  (let ((card (with-introspection-box (card parent gtk)
                :vertical :css-class "card")))
    (set-introspection-property card 'vexpand nil)
    (let ((body (with-introspection-box (body card gtk)
                  :vertical :spacing 15 :css-class "card-content")))
      (set-introspection-property body 'visible
                                  (state-value "layerInformationVisible"))
      (dolist (spec '((margin-top . 14) (margin-bottom . 14)
                      (margin-start . 14) (margin-end . 14)))
        (set-introspection-property body (car spec) (cdr spec)))
      (make-panel card "LAYER INFORMATION"
                  :active nil
                  :on-clicked
                  (lambda ()
                    (set-introspection-property
                     body 'visible (toggle-state "layerInformationVisible"))))
      (labels ((rebuild ()
                 (dolist (child (box-children body))
                   (call-introspection-method body 'remove child))
                 (dolist (pair (or (hyprland-layers) *layer-titles*))
                   (make-layer-row body (car pair)
                                   (cdr (assoc (car pair) *layer-titles*
                                               :test #'string=))
                                   (cdr pair)))))
        (rebuild)
        (add-repeating-timeout 2000 #'rebuild)))
    card))

;;;; --- system tray --------------------------------------------------------

(defun make-system-tray (parent)
  "The tray strip.

AstalTray hands out Gtk menu models and dbusmenu action groups, neither of
which the introspection binding can marshal to a GtkMenuButton. Rather than
render broken buttons, this counts the StatusNotifierItem services the tray
is hosting."
  (let* ((row (with-introspection-box (row parent gtk)
                 :horizontal :spacing 3 :css-class "system-tray"))
         (label (with-introspection-label (label gtk "TRAY") :halign :start)))
    (gir:invoke (label 'add-css-class) "special-entry")
    (append-introspection-children row label)
    (labels ((refresh ()
               (run-command-async
                "busctl --user list 2>/dev/null | grep -c StatusNotifierItem"
                (lambda (output)
                  (let ((count (or (ignore-errors
                                     (parse-integer (string-trim " " output)
                                                    :junk-allowed t))
                                   0)))
                    (set-introspection-property
                     label 'label (format nil "~a TRAY ITEMS" count)))))))
      (refresh)
      (add-repeating-timeout 5000 #'refresh))
    row))
