;;;; panels.lisp --- the small dashboard panels.
;;;;
;;;; Ports decoration/Ornaments.tsx, decoration/Alert.tsx,
;;;; card/favorites-item.tsx, card/exploit-deck.tsx, modules/workspace.tsx and
;;;; modules/wallpaper.tsx.
;;;;
;;;; Each function appends its widget to PARENT and returns it.

(load (merge-pathnames "state.lisp"
                       (or *load-truename* *default-pathname-defaults*)))
(load (merge-pathnames "card-kit.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (gio "Gio" "2.0")
  (glib "GLib" "2.0"))

(defun box-children (box)
  "Every child of BOX, in order. GTK 4 has no children accessor."
  (let ((child (call-introspection-method box 'get-first-child))
        (children '()))
    (loop while child
          do (push child children)
             (setf child (call-introspection-method child 'get-next-sibling)))
    (nreverse children)))

;;;; --- decorations --------------------------------------------------------

(defun make-ornaments (parent)
  "The protocol-access strip above the cards."
  (let ((row (with-introspection-box (row parent gtk)
               :horizontal :css-class "ornaments")))
    (set-introspection-property row 'halign (gir:nget gtk "Align" :fill))
    (set-introspection-property row 'margin-bottom 20)
    (append-introspection-children
     row
     (make-introspection-picture
      gtk (namestring (merge-pathnames "ProtocolAccessControl.svg" *asset-dir*))
      :content-fit :contain)
     (with-introspection-box (spacer row gtk) :horizontal)
     (make-introspection-picture
      gtk (namestring (merge-pathnames "ornament/ornament.svg" *asset-dir*))
      :content-fit :contain))
    row))

(defun make-alert (parent)
  "The neural-sync alert strip."
  (let ((row (with-introspection-box (row parent gtk) :horizontal)))
    (set-introspection-property row 'halign (gir:nget gtk "Align" :fill))
    (append-introspection-children
     row
     (make-introspection-picture
      gtk (namestring (merge-pathnames "AlertNeuralSync.svg" *asset-dir*))
      :content-fit :contain))
    row))

;;;; --- small cards --------------------------------------------------------

(defun make-favorites-item (parent)
  "A collapsed card that only shows its panel, as in the TSX."
  (let ((card (with-introspection-box (card parent gtk)
                :vertical :css-class "card")))
    (set-introspection-property card 'vexpand nil)
    (set-introspection-property card 'hexpand nil)
    (make-panel card "FAVORITES ITEM")
    card))

(defun make-exploit-deck (parent &key (on-toggle nil))
  "A card with an empty body, toggled by its panel."
  (let ((card (with-introspection-box (card parent gtk)
                :vertical :css-class "card")))
    (set-introspection-property card 'vexpand nil)
    (let ((body (with-introspection-box (body card gtk)
                  :vertical :css-class "card-content")))
      (set-introspection-property body 'visible nil)
      (make-panel card "EXPLOIT DECK"
                  :on-clicked
                  (lambda ()
                    (let ((visible (toggle-state "exploitDeckVisible")))
                      (set-introspection-property body 'visible visible)
                      (when on-toggle (funcall on-toggle visible))))))
    card))

;;;; --- workspaces ---------------------------------------------------------

(defun hyprland-workspaces ()
  "Workspace ids and names, sorted by id, from hyprctl."
  (let* ((text (run-command-raw "hyprctl -j workspaces 2>/dev/null"))
         (parsed (and text (handler-case (json-read-string text)
                             (error () nil)))))
    (when (listp parsed)
      (sort (remove-if-not #'hash-table-p parsed)
            (lambda (left right)
              (< (or (gethash "id" left) 0)
                 (or (gethash "id" right) 0)))))))

(defun focus-workspace (workspace-id)
  "Switch Hyprland to WORKSPACE-ID."
  (run-command-raw (format nil "hyprctl dispatch workspace ~a 2>/dev/null"
                           workspace-id)))

(defun hyprland-focused-workspace-id ()
  (let* ((text (run-command-raw "hyprctl activeworkspace -j 2>/dev/null"))
         (parsed (and text (handler-case (json-read-string text)
                             (error () nil)))))
    (and (hash-table-p parsed) (gethash "id" parsed))))

(defun make-workspaces (parent)
  "A row of workspace buttons; click or hover switches to one."
  (let ((row (with-introspection-box (row parent gtk)
               :horizontal :spacing 10 :css-class "workspace-container")))
    (set-introspection-property row 'halign (gir:nget gtk "Align" :fill))
    (set-introspection-property row 'valign (gir:nget gtk "Align" :fill))
    (let ((buttons (make-hash-table)))
      (flet ((rebuild ()
               (dolist (child (box-children row))
                 (call-introspection-method row 'remove child))
                 (clrhash buttons)
                 (let ((focused (hyprland-focused-workspace-id)))
                   (dolist (workspace (hyprland-workspaces))
                     (let* ((id (gethash "id" workspace))
                            (button (gir:invoke (gtk "Button" 'new)))
                            (item (gir:invoke (gtk "Box" 'new)
                                              (gir:nget gtk "Orientation" :horizontal)
                                              5)))
                       (gir:invoke (item 'add-css-class)
                                   (if (= id focused) "focused-item" "item"))
                       (set-introspection-property item 'hexpand t)
                       (call-introspection-method button 'set-child item)
                       (set-introspection-property button 'tooltip-text
                                                   (format nil "Click to change into workspace ~a" id))
                       (connect-introspection-signal
                        button "clicked"
                        (lambda (&rest arguments)
                          (declare (ignore arguments))
                          (focus-workspace id)))
                       (call-introspection-method row 'append button)
                       (setf (gethash id buttons) item))))))
        ;; Rebuild when the workspace set changes. A 500 ms poll is cheaper to
        ;; reason about than a signal per property and matches the dashboard's
        ;; other refresh cycles.
        (rebuild)
        (let ((signature nil))
          (add-repeating-timeout
           500
           (lambda ()
             (let ((now (format nil "~{~a~^,~}"
                                (mapcar (lambda (workspace)
                                          (gethash "id" workspace))
                                        (hyprland-workspaces)))))
               (unless (equal now signature)
                 (setf signature now)
                 (rebuild))))))))
    row))

;;;; --- wallpaper ----------------------------------------------------------

(defun wallpaper-path ()
  "The cached wallpaper path, or an empty string."
  (let ((config (read-json *wallpaper-json* nil)))
    (cond
      ((hash-table-p config) (or (gethash "path" config) ""))
      ((stringp config) config)
      (t ""))))

(defun make-wallpaper (parent)
  "The wallpaper picture, refreshed when its cache file changes."
  (let ((picture (make-introspection-picture gtk "" :content-fit :cover)))
    (set-introspection-property picture 'can-shrink t)
    (set-introspection-property picture 'halign (gir:nget gtk "Align" :fill))
    (set-introspection-property picture 'valign (gir:nget gtk "Align" :fill))
    (set-introspection-property picture 'hexpand t)
    (append-introspection-children parent picture)
    (flet ((refresh ()
             (let ((path (wallpaper-path)))
               (when (plusp (length path))
                 (call-introspection-method picture 'set-filename path)))))
      ;; The cache file is rewritten by `ags request updatewallpaper`.
      (monitor-cache-file *wallpaper-json* #'refresh)
      ;; Also ask awww directly, so a fresh session shows the live wallpaper.
      (run-command-async
       "awww query 2>/dev/null | sed 's/.*image: //'"
       (lambda (output)
         (let ((path (string-trim '(#\Space #\Newline) output)))
           (when (plusp (length path))
             (let ((table (make-hash-table :test #'equal)))
               (setf (gethash "path" table) path)
               (write-json *wallpaper-json* table))
             (refresh)))))
      #'refresh)))
