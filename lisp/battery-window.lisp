;;;; Battery card pilot: AGS `card/data-stream/battery-info.tsx` rendered from
;;;; SBCL with GTK4 + AstalBattery through GObject Introspection.
;;;;
;;;; Built on the introspection layer of ~/Workspace/domain-specific-language-lisp.
;;;; Run: sbcl --load lisp/battery-window.lisp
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
  (battery-namespace "AstalBattery" "0.1")
  (power-profiles-namespace "AstalPowerProfiles" "0.1"))

(defparameter *battery* (gir:invoke (battery-namespace 'get-default)))
(defparameter *power-profiles*
  (gir:invoke (power-profiles-namespace 'get-default)))

;;;; --- enum names ---------------------------------------------------------

(define-introspection-enum-names battery-state-name
  ("UNKNOWN" "CHARGING" "DISCHARGING" "EMPTY" "FULLY CHARGED"
   "PENDING CHARGE" "PENDING DISCHARGE"))

(define-introspection-enum-names battery-technology-name
  ("UNKNOWN" "LITHIUM ION" "LITHIUM POLYMER" "LITHIUM IRON PHOSPHATE"
   "LEAD ACID" "NICKEL CADMIUM" "NICKEL METAL HYDRIDE" "NICKEL ZINC"
   "SILVER ZINC" "LITHIUM SOLID POLYMER"))

(define-introspection-enum-names battery-warning-name
  ("UNKNOWN" "NONE" "DISCHARGING" "LOW" "CRITICAL" "ACTION"))

;;;; --- shared state -------------------------------------------------------

(defparameter *full-report-label* nil
  "The label showing the full `upower -i` report, for refresh.")

(defun battery-field (property-name &optional (default-value "-"))
  (read-introspection-property *battery* property-name default-value))

(defun percentage-text ()
  (if (battery-field 'is-present nil)
      (format nil "~d%" (round (* 100 (battery-field 'percentage 0))))
      "N/A"))

(defun state-text ()
  (if (battery-field 'is-present nil)
      (battery-state-name (battery-field 'state 0))
      "N/A"))

(defun seconds-as-hours-and-minutes (seconds)
  (if (or (null seconds) (not (numberp seconds)) (<= seconds 0))
      "-"
      (format nil "~dh ~dmin" (floor seconds 3600) (floor (mod seconds 3600) 60))))

(defun energy-text (property-name)
  (format nil "~,2f Wh" (or (battery-field property-name 0) 0)))

(defun upower-report ()
  "The full `upower -i` report for the battery device, uppercased."
  (handler-case
      (string-right-trim
       "
"
       (uiop:run-program
        "upower -i $(upower -e | grep BAT) 2>/dev/null | tr '[:lower:]' '[:upper:]'"
        :output :string))
    (error () "-")))

;;;; --- data columns -------------------------------------------------------

(defun upower-field (grep-pattern column)
  "One field from `upower -i`, uppercased and trimmed like the AGS card."
  (handler-case
      (string-upcase
       (string-trim " "
                    (string-right-trim
                     "
"
                     (uiop:run-program
                      (format nil "upower -i $(upower -e | grep BAT) | grep '~a' | cut -d: -f~d | sed 's/^ *//'"
                              grep-pattern column)
                      :output :string))))
    (error () "-")))

(defun field-pairs ()
  `(("NATIVE PATH" . ,(upower-field "native-path" 2))
    ("HAS HISTORY" . ,(upower-field "has history" 2))
    ("STATE" . ,(upower-field "state" 2))
    ("ENERGY-FULL" . ,(upower-field "energy-full:" 2))
    ("TIME-TO-EMPTY" . ,(upower-field "time to empty:" 2))
    ("ACTIVE PROFILE" . ,(string-upcase
                          (or (read-introspection-property
                               *power-profiles* 'active-profile "")
                              "-")))))

(defun field-pairs-2 ()
  `(("VENDOR" . ,(upower-field "vendor" 2))
    ("HAS STATISTICS" . ,(upower-field "has statistics" 2))
    ("WARNING LEVEL" . ,(upower-field "warning-level" 2))
    ("ENERGY-FULL-DESIGN" . ,(upower-field "energy-full-design:" 2))
    ("PERCENTAGE" . ,(upower-field "percentage:" 2))
    ("PERFORMANCE DEGRADED" . ,(if (battery-field 'performance-degraded
                                                  (read-introspection-property
                                                   *power-profiles*
                                                   'performance-degraded nil))
                                   "YES" "NO"))))

(defun field-pairs-3 ()
  `(("POWER SUPPLY" . ,(upower-field "power supply" 2))
    ("PRESENT" . ,(upower-field "present" 2))
    ("ENERGY" . ,(upower-field "energy:" 2))
    ("ENERGY-RATE" . ,(upower-field "energy-rate:" 2))
    ("CAPACITY" . ,(upower-field "capacity:" 2))
    ("POWERPROFILE VERSION" . ,(string-upcase
                                (or (read-introspection-property
                                     *power-profiles* 'version "")
                                    "-")))))

(defun field-pairs-4 ()
  `(("UPDATED" . ,(upower-field "updated" 2))
    ("RECHARGEABLE" . ,(upower-field "rechargeable" 2))
    ("ENERGY-EMPTY" . ,(upower-field "energy-empty:" 2))
    ("VOLTAGE" . ,(upower-field "voltage:" 2))
    ("TECHNOLOGY" . ,(upower-field "technology:" 2))
    ("BATTERY AWARE" . ,(handler-case
                            (string-upcase
                             (string-trim " "
                                          (string-right-trim
                                           "
"
                                           (uiop:run-program
                                            "powerprofilesctl query-battery-aware | cut -d: -f2 | tr -d ' '"
                                            :output :string))))
                          (error () "-")))))

;;;; --- card body ---------------------------------------------------------

(defun make-card-body (card window)
  (declare (ignore window))
  (let ((card-content (with-introspection-box (card-content card gtk)
                        :vertical :css-class "card-content")))
    (let ((content-outer (with-introspection-box (content-outer card-content gtk)
                           :horizontal :css-class "content")))
      (set-introspection-property content-outer 'hexpand t)
      (set-introspection-property content-outer 'halign (gir:nget gtk "Align" :fill))
      (let ((columns (with-introspection-box (columns content-outer gtk)
                       :horizontal)))
        (set-introspection-property columns 'hexpand t)
        (set-introspection-property columns 'halign (gir:nget gtk "Align" :fill))
        (make-entry-column columns (field-pairs))
        (make-entry-column columns (field-pairs-2))
        (make-entry-column columns (field-pairs-3))
        (make-entry-column columns (field-pairs-4))))
    (let ((extended (with-introspection-box (extended card-content gtk)
                      :horizontal :css-class "extended-content")))
      (let ((scrolled (make-introspection-scrolled-window gtk
                          :min-width 100 :min-height 55)))
        (set-introspection-property scrolled 'hexpand t)
        (append-introspection-children extended scrolled)
        (let ((report-box (with-introspection-box (report-box scrolled gtk)
                            :horizontal :spacing 20 :attach :set-child)))
          (set-introspection-property report-box 'valign
                                      (gir:nget gtk "Align" :start))
          (let ((report (with-introspection-label (report gtk (upower-report))
                          :halign :start)))
            (set-introspection-property report 'valign
                                        (gir:nget gtk "Align" :start))
            (setf *full-report-label* report)
            (append-introspection-children report-box report)))))))

;;;; --- live updates -------------------------------------------------------

(defun refresh-labels (&rest arguments)
  "Recompute every value that can change while the card is open."
  (declare (ignore arguments))
  (dolist (pair `(("PERCENTAGE" . ,(percentage-text))
                  ("STATE" . ,(state-text))
                  ("ENERGY" . ,(energy-text 'energy))
                  ("ENERGY-RATE" . ,(format nil "~,2f W"
                                            (or (battery-field 'energy-rate 0) 0)))
                  ("TIME-TO-EMPTY" . ,(seconds-as-hours-and-minutes
                                       (battery-field 'time-to-empty 0)))
                  ("PRESENT" . ,(if (battery-field 'is-present nil) "YES" "NO"))))
    (refresh-introspection-value-label *value-labels* (car pair) (cdr pair)))
  (when *full-report-label*
    (set-introspection-property *full-report-label* 'label (upower-report))))

;;;; --- application --------------------------------------------------------

(define-introspection-application
    (main gtk "org.example.battery-card"
     :title "Battery card — SBCL + libastal"
     :width 900 :height 220
     :css-file *style-path*)
    (application window)
  (load-introspection-css-data ((gir:invoke (window 'get-display))
                                *panel-active-css* gtk))
  (connect-introspection-property-notifications *battery* #'refresh-labels
    :percentage :state :is-present)
  (connect-introspection-property-notifications *power-profiles* #'refresh-labels
    :active-profile)
  (make-card window "BATTERY" #'make-card-body))

(main)
