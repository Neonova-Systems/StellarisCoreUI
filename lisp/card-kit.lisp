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

(define-introspection-namespaces
  (adw "Adw" "1"))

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

(defun draw-chamfered-background (cr width height
                                  &key (notch-size 10)
                                    (notches '(:top-right))
                                    (background '(0.0d0 0.0d0 0.0d0 0.4d0))
                                    (border '(0.043d0 0.071d0 0.2d0 1.0d0))
                                    (border-size 1))
  "A rectangle with the corners in NOTCHES cut off.

NOTCHES is a list of :top-left, :top-right, :bottom-right and :bottom-left.
A corner not in the list stays square. BACKGROUND and BORDER are
(red green blue alpha) lists. Mirrors draw-function.tsx."
  (flet ((notched (corner) (member corner notches)))
    (let ((w (float width 1.0d0))
          (h (float height 1.0d0))
          (size (float notch-size 1.0d0)))
      (if (notched :top-left)
          (progn (cairo-move-to cr 0.0d0 size) (cairo-line-to cr size 0.0d0))
          (cairo-move-to cr 0.0d0 0.0d0))
      (if (notched :top-right)
          (progn (cairo-line-to cr (- w size) 0.0d0)
                 (cairo-line-to cr w size))
          (cairo-line-to cr w 0.0d0))
      (if (notched :bottom-right)
          (progn (cairo-line-to cr w (- h size))
                 (cairo-line-to cr (- w size) h))
          (cairo-line-to cr w h))
      (if (notched :bottom-left)
          (progn (cairo-line-to cr size h)
                 (cairo-line-to cr 0.0d0 (- h size)))
          (cairo-line-to cr 0.0d0 h))
      (cairo-close-path cr)
      (destructuring-bind (red green blue alpha) background
        (cairo-set-source-rgba cr red green blue alpha))
      (cairo-fill-preserve cr)
      (destructuring-bind (red green blue alpha) border
        (cairo-set-source-rgba cr red green blue alpha))
      (cairo-set-line-width cr (float border-size 1.0d0))
      (cairo-stroke cr))))

(cffi:defcallback draw-chamfer :void
    ((area :pointer) (cr :pointer) (width :int) (height :int) (data :pointer))
  (declare (ignore area))
  (let ((drawer (trampoline-function data)))
    (funcall drawer cr width height)))

(defun box-children (box)
  "Every child of BOX, in order. GTK 4 has no children accessor."
  (let ((child (call-introspection-method box 'get-first-child))
        (children '()))
    (loop while child
          do (push child children)
             (setf child (call-introspection-method child 'get-next-sibling)))
    (nreverse children)))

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

(defun make-panel (parent title
                   &key on-clicked on-right-click tooltip
                     (active t) (decoration t) children-right)
  "The header row: indicator, chamfered background, decoration, name.

Mirrors create-panel.tsx. ON-CLICKED and ON-RIGHT-CLICK attach click
gestures, TOOLTIP sets the tooltip text, ACTIVE colours the indicator,
DECORATION adds the ornament image, and CHILDREN-RIGHT are extra widgets
after the spacer. Drag-to-reorder is not ported."
  (let ((panel (with-introspection-box (panel parent gtk)
                 :horizontal :css-class "panel")))
    (when tooltip
      (set-introspection-property panel 'tooltip-text tooltip))
    (let ((indicator (with-introspection-box (indicator panel gtk) :horizontal)))
      (set-introspection-property indicator 'width-request 5)
      (gir:invoke (indicator 'add-css-class)
                  (if active "panel-active" "panel-inactive")))
    (let ((overlay (gir:invoke (gtk "Overlay" 'new))))
      (append-introspection-children panel overlay)
      ;; Chamfered background behind the content.
      (let ((area (gir:invoke (gtk "DrawingArea" 'new))))
        (set-introspection-property area 'halign (gir:nget gtk "Align" :fill))
        (set-introspection-property area 'valign (gir:nget gtk "Align" :fill))
        (set-introspection-property area 'hexpand t)
        (gir:invoke (area 'set-draw-func)
                    (cffi:callback draw-chamfer)
                    (make-trampoline
                     (lambda (cr width height)
                       (draw-chamfered-background
                        cr width (+ height 21)
                        :notch-size 13
                        :notches '(:top-right)
                        :background '(0.039d0 0.063d0 0.18d0 1.0d0)
                        :border '(0.039d0 0.063d0 0.18d0 0.0d0))))
                    (cffi:callback destroy-nothing))
        (call-introspection-method overlay 'set-child area))
      (let ((content (with-introspection-box (content overlay gtk)
                       :horizontal :spacing 5 :css-class "content"
                       :attach nil)))
        (add-introspection-overlay-child overlay content)
        (when decoration
          (append-introspection-children
           content
           (make-introspection-image gtk
                                     (namestring (merge-pathnames
                                                  "decoration.svg" *asset-dir*))
                                     :pixel-size 16)))
        (append-introspection-children
         content
         (with-introspection-label (title-label gtk title) :halign :start))
        (let ((spacer (with-introspection-box (spacer content gtk) :horizontal)))
          (set-introspection-property spacer 'hexpand t))
        (dolist (child children-right)
          (append-introspection-children content child))))
    (when on-clicked
      (let ((gesture (gir:invoke (gtk "GestureClick" 'new))))
        (set-introspection-property gesture 'button 1)
        (connect-introspection-signal
         gesture "pressed"
         (lambda (&rest arguments)
           (declare (ignore arguments))
           (funcall on-clicked)))
        (gir:invoke (panel 'add-controller) gesture)))
    (when on-right-click
      (let ((gesture (gir:invoke (gtk "GestureClick" 'new))))
        (set-introspection-property gesture 'button 3)
        (connect-introspection-signal
         gesture "pressed"
         (lambda (&rest arguments)
           (declare (ignore arguments))
           (funcall on-right-click)))
        (gir:invoke (panel 'add-controller) gesture)))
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
                    cr width height
                    :notch-size notch-size
                    :notches '(:top-right)
                    :background '(0.082d0 0.125d0 0.322d0 1.0d0)
                    :border '(0.043d0 0.071d0 0.2d0 1.0d0))))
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


;;;; --- segmented slider ----------------------------------------------------
;;;
;;; Port of helper/create-slider.tsx. The track holds one button per segment,
;;; the segment count follows the measured track width, and dragging anywhere
;;; on the track sets the value. The TSX recomputes the count on allocation
;;; with fallback timeouts; here the same happens on notify::width plus a few
;;; short retries, because the first allocation can report zero.

(eval-when (:compile-toplevel :load-toplevel :execute)
  (defstruct segmented-slider
  overlay
  track
  segments
  (value 0)
  (disabled nil)
  (on-change nil)
  (count 0)
  (dragging nil)
  (drag-start-x 0.0d0)))

(defun slider-fill-count (slider)
  "How many segments the current value fills."
  (let ((count (segmented-slider-count slider)))
    (if (zerop count)
        0
        (max 0 (ceiling (* (/ (segmented-slider-value slider) 100.0d0) count))))))

(defun slider-segment-widgets (slider)
  "Every segment box, in track order. GTK 4 has no children accessor."
  (coerce (segmented-slider-segments slider) 'list))

(defun slider-apply-segment-classes (slider)
  "Recompute every segment's filled, focus and animation classes."
  (let* ((filled (slider-fill-count slider))
         (focus-index (max 0 (1- filled)))
         (trailing-1 (max 0 (- filled 2)))
         (trailing-2 (max 0 (- filled 3)))
         (trailing-3 (max 0 (- filled 4))))
    (loop for segment in (slider-segment-widgets slider)
          for index from 0
          do (dolist (class '("filled" "focus" "dragging"
                              "apply-motion-slider1" "apply-motion-slider2"
                              "apply-motion-slider3"))
               (gir:invoke (segment 'remove-css-class) class))
             (when (< index filled)
               (gir:invoke (segment 'add-css-class) "filled"))
             (when (and (plusp trailing-1) (= index trailing-1))
               (gir:invoke (segment 'add-css-class) "apply-motion-slider1"))
             (when (and (plusp trailing-2) (= index trailing-2))
               (gir:invoke (segment 'add-css-class) "apply-motion-slider2"))
             (when (and (plusp trailing-3) (= index trailing-3))
               (gir:invoke (segment 'add-css-class) "apply-motion-slider3"))
             (when (= index focus-index)
               (gir:invoke (segment 'add-css-class) "focus")
               (when (segmented-slider-dragging slider)
                 (gir:invoke (segment 'add-css-class) "dragging"))))))

(defun slider-set-value (slider percent &key (notify nil))
  "Clamp PERCENT and repaint. With NOTIFY, also call the change handler."
  (let ((clamped (max 0 (min 100 (round percent)))))
    (setf (segmented-slider-value slider) clamped)
    (slider-apply-segment-classes slider)
    (when (and notify (segmented-slider-on-change slider))
      (funcall (segmented-slider-on-change slider) clamped))
    clamped))

(defun slider-set-from-segment (slider index &key (notify t))
  (let ((count (segmented-slider-count slider)))
    (when (plusp count)
      (slider-set-value slider (* 100.0d0 (/ (1+ index) count)) :notify notify))))

(defun slider-set-from-position (slider x)
  (let ((width (call-introspection-method (segmented-slider-track slider) 'get-width))
        (count (segmented-slider-count slider)))
    (when (and (plusp width) (plusp count))
      (let* ((ratio (max 0.0d0 (min 1.0d0 (/ (float x 1.0d0) (float width 1.0d0)))))
             (index (min (1- count) (floor (* ratio count)))))
        (slider-set-from-segment slider index)))))

(defun slider-build-segments (slider)
  "Create the segment buttons once, at the slider's fixed count.

The TSX recomputes the count from the measured track width. Segment buttons
widen the track, so a width-driven rebuild feeds back into itself and can
run away. A fixed count looks the same and cannot."
  (let* ((count (segmented-slider-count slider))
         (track (segmented-slider-track slider))
         (segments (make-array 0 :adjustable t :fill-pointer 0)))
    (dotimes (index count)
      (let ((button (gir:invoke (gtk "Button" 'new)))
            (segment (gir:invoke (gtk "Box" 'new)
                                 (gir:nget gtk "Orientation" :horizontal)
                                 0)))
        (gir:invoke (button 'add-css-class) "slider-segment-button")
        (gir:invoke (segment 'add-css-class) "slider-segment")
        (call-introspection-method button 'set-child segment)
        (connect-introspection-signal
         button "clicked"
         (lambda (&rest arguments)
           (declare (ignore arguments))
           (unless (segmented-slider-disabled slider)
             (slider-set-from-segment slider index))))
        (call-introspection-method track 'append button)
        (vector-push-extend segment segments)))
    (setf (segmented-slider-segments slider) segments)
    (slider-apply-segment-classes slider)))

(cffi:defcallback slider-drag-begin :void
    ((gesture :pointer) (start-x :double) (start-y :double) (data :pointer))
  (declare (ignore gesture start-y))
  (let ((slider (trampoline-function data)))
    (unless (segmented-slider-disabled slider)
      (setf (segmented-slider-dragging slider) t)
      (setf (segmented-slider-drag-start-x slider) start-x)
      (slider-set-from-position slider start-x))))

(cffi:defcallback slider-drag-update :void
    ((gesture :pointer) (offset-x :double) (offset-y :double) (data :pointer))
  (declare (ignore gesture offset-y))
  (let ((slider (trampoline-function data)))
    (unless (segmented-slider-disabled slider)
      (slider-set-from-position slider (+ (segmented-slider-drag-start-x slider) offset-x)))))

(cffi:defcallback slider-drag-end :void
    ((gesture :pointer) (offset-x :double) (offset-y :double) (data :pointer))
  (declare (ignore gesture offset-x offset-y))
  (setf (segmented-slider-dragging (trampoline-function data)) nil))

(defun make-slider (parent &key (value 0) (on-change nil) (disabled nil)
                             (segments 48))
  "The segmented slider from helper/create-slider.tsx.

Appends it to PARENT and returns the slider struct, so the caller can move it
with SLIDER-SET-VALUE."
  (let* ((overlay (gir:invoke (gtk "Overlay" 'new)))
         (track (gir:invoke (gtk "Box" 'new)
                            (gir:nget gtk "Orientation" :horizontal) 1))
         (slider (make-segmented-slider
                  :overlay overlay :track track :count segments
                  :value value :on-change on-change
                  :disabled disabled
                  :segments (make-array 0 :adjustable t :fill-pointer 0))))
    (declare (ignorable slider))
    (gir:invoke (track 'add-css-class) "slider-segment-track")
    (when disabled
      (gir:invoke (track 'add-css-class) "disabled"))
    (set-introspection-property track 'halign (gir:nget gtk "Align" :fill))
    (set-introspection-property track 'hexpand t)
    (call-introspection-method overlay 'set-child track)
    ;; Two ornament triangles pinned to the right edge.
    (dolist (spec '(("ornament/triangle-invert.svg" . :top)
                    ("ornament/triangle.svg" . :bottom)))
      (let ((clamp (make-introspection-clamp adw :maximum-size 4)))
        (set-introspection-property clamp 'margin-end 2)
        (set-introspection-property clamp 'halign (gir:nget gtk "Align" :end))
        (set-introspection-property clamp 'valign
                                    (gir:nget gtk "Align"
                                              (if (eq (cdr spec) :top) :start :end)))
        (let ((picture (make-introspection-picture
                        gtk (namestring (merge-pathnames (car spec) *asset-dir*))
                        :content-fit :contain)))
          (set-introspection-property picture 'can-shrink t)
          (call-introspection-method clamp 'set-child picture))
        (add-introspection-overlay-child overlay clamp)))
    (append-introspection-children parent overlay)
    ;; Drag anywhere on the track.
    (let ((gesture (gir:invoke (gtk "GestureDrag" 'new))))
      (connect-introspection-signal
       gesture "drag-begin"
       (lambda (&rest arguments)
         ;; The first two signal arguments are start-x and start-y.
         (let ((start-x (second arguments)))
           (unless (segmented-slider-disabled slider)
             (setf (segmented-slider-dragging slider) t)
             (setf (segmented-slider-drag-start-x slider)
                   (if (numberp start-x) (float start-x 1.0d0) 0.0d0))
             (slider-set-from-position
              slider (segmented-slider-drag-start-x slider))))))
      (connect-introspection-signal
       gesture "drag-update"
       (lambda (&rest arguments)
         (let ((offset-x (first arguments)))
           (unless (segmented-slider-disabled slider)
             (slider-set-from-position
              slider (+ (segmented-slider-drag-start-x slider)
                        (if (numberp offset-x) (float offset-x 1.0d0) 0.0d0)))))))
      (connect-introspection-signal
       gesture "drag-end"
       (lambda (&rest arguments)
         (declare (ignore arguments))
         (setf (segmented-slider-dragging slider) nil)))
      (gir:invoke (track 'add-controller) gesture))
    (slider-build-segments slider)
    slider))
