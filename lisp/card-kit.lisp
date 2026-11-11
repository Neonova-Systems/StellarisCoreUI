;;;; card-kit.lisp --- the shared card scaffolding for the Lisp pilots.
;;;;
;;;; Every data-stream card is a card box, a panel header, and a body. The
;;;; five pilots each carried their own copy of that scaffolding; this file is
;;;; the single copy.
;;;;
;;;; A card window loads the kit, then this file:
;;;;
;;;;   (load (merge-pathnames "card-kit.lisp" *load-truename*))
;;;;
;;;; and builds its body with MAKE-CARD.

(load (merge-pathnames "support.lisp"
                       (or *load-truename* *default-pathname-defaults*)))

(defparameter *asset-dir*
  (merge-pathnames #P"../assets/"
                   (or *load-truename* *default-pathname-defaults*))
  "The AGS assets directory, resolved from this file.")

(defparameter *style-path*
  (merge-pathnames "style.css"
                   (make-pathname :name nil :type nil
                                  :defaults (or *load-truename*
                                                *default-pathname-defaults*)))
  "The compiled stylesheet next to this file.")

(defparameter *panel-active-css*
  ".panel-active { min-width: 5px; background-color: #3353F3; }"
  "The active-panel indicator rule, shared by every card.")

(defparameter *value-labels* (make-hash-table :test #'equal)
  "Entry name to value label, so a refresh can find it again.")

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
  (let ((drawer (trampoline-function data)))
    (funcall drawer cr width height)))

;;;; --- entries ------------------------------------------------------------

(defun make-entry (parent entry-name entry-value
                   &key important copyable children font-size
                     (orientation :vertical))
  "NAME: over VALUE, or beside it when ORIENTATION is :horizontal.

Mirrors helper/create-entry-content.tsx. IMPORTANT adds the ornament before
the name, COPYABLE marks the value and copies it on click, CHILDREN are extra
widgets beside the value, and FONT-SIZE adds a matching CSS class. The value
label is registered in *VALUE-LABELS* under ENTRY-NAME."
  (let* ((horizontal (eq orientation :horizontal))
         (row (with-introspection-box (row parent gtk) orientation
                :spacing (if horizontal 3 1)))
         (name-row (with-introspection-box (name-row row gtk)
                     :horizontal :spacing 2))
         (value-row (with-introspection-box (value-row row gtk)
                      :horizontal :spacing 4)))
    (set-introspection-property name-row 'halign (gir:nget gtk "Align" :start))
    (set-introspection-property value-row 'halign (gir:nget gtk "Align" :start))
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
       :css-classes '("alt-start-animation")))
    (let ((value-label
            (with-introspection-label (value-label gtk (or entry-value ""))
              :halign :start
              :css-classes (if copyable
                               '("value" "start-animation" "copyable")
                               '("value" "start-animation")))))
      (set-introspection-property value-label 'hexpand t)
      (setf (gethash entry-name *value-labels*) value-label)
      (when font-size
        (gir:invoke (value-label 'add-css-class)
                    (format nil "entry-font-~a" font-size)))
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
        (append-introspection-children value-row child)))
    row))

(defun make-entry-column (parent pair-list &key copyable)
  "A vertical ENTRY column, one MAKE-ENTRY per pair."
  (let ((column (with-introspection-box (column parent gtk)
                  :vertical :spacing 8 :css-class "entry")))
    (set-introspection-property column 'hexpand t)
    (set-introspection-property column 'halign (gir:nget gtk "Align" :fill))
    (dolist (pair pair-list)
      (make-entry column (car pair) (cdr pair) :copyable copyable))
    column))

;;;; --- panel and card -----------------------------------------------------

(defun make-panel (parent title)
  "The header row: indicator, decoration image, name. Like create-panel.tsx."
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
         (with-introspection-label (title-label gtk title) :halign :start))
        (let ((spacer (with-introspection-box (spacer content gtk) :horizontal)))
          (set-introspection-property spacer 'hexpand t))))
    panel))

(defun make-card (window title body)
  "A card box with a panel header, then BODY called with the card and window.

BODY builds the card content, usually a card-content box."
  (let ((card (with-introspection-box (card window gtk)
                :vertical :css-class "card" :attach :set-child)))
    (with-introspection-properties
        (card :margin-start 12 :margin-end 12
              :margin-top 12 :margin-bottom 12)
      (make-panel card title)
      (funcall body card window))
    card))

;;;; --- utility button -----------------------------------------------------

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
                (make-trampoline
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
