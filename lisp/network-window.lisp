;;;; Network card pilot: AGS `card/data-stream/network-info.tsx` rendered from
;;;; SBCL with GTK4 + AstalNetwork through GObject Introspection.
;;;;
;;;; Additive migration: the AGS card is untouched. Rollback is
;;;; `git rm lisp/network-window.lisp`.
;;;;
;;;; Run: sbcl --load lisp/network-window.lisp
;;;; CSS: sass --no-source-map style.scss lisp/style.css

(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))
(ql:quickload '(:cl-gobject-introspection :uiop) :silent t)
(load (or (uiop:getenv "DSL_KIT_LOAD")
          "/usr/local/lib/domain-specific-language-lisp/load.lisp"))
(use-package :dsl-kit)

(define-introspection-namespaces
  (gtk "Gtk" "4.0")
  (adw "Adw" "1")
  (glib "GLib" "2.0")
  (network-namespace "AstalNetwork" "0.1"))

(defparameter *network* (gir:invoke (network-namespace 'get-default)))
(defparameter *wifi* (gir:invoke (*network* 'get-wifi)))

(defparameter *asset-dir*
  (merge-pathnames #P"../assets/"
                   (or *load-truename* *default-pathname-defaults*)))

(defparameter *style-path*
  (merge-pathnames "style.css"
                   (make-pathname :name nil :type nil
                                  :defaults *load-truename*)))

(defparameter *noise-grid-paths*
  (list (namestring (merge-pathnames "NoiseGrid-variant1.svg" *asset-dir*))
        (namestring (merge-pathnames "NoiseGrid-variant2.svg" *asset-dir*))))

;;;; --- enum names ---------------------------------------------------------

(define-introspection-enum-names wifi-mode-name
  ("UNKNOWN" "AD-HOC" "MANAGED" "ACCESS POINT" "MESH"))

;;;; --- shell data ---------------------------------------------------------

(defun run-command (command)
  "Run COMMAND through dash and return its output, uppercased and trimmed.

Returns \"-\" when the command fails, so a missing tool shows a dash instead of
an empty label."
  (handler-case
      (string-upcase
       (string-trim '(#\Space #\Tab #\Newline)
                    (uiop:run-program (list "dash" "-c" command)
                                      :output :string
                                      :ignore-error-status t)))
    (error () "-")))

(defun wifi-field (property-name &optional (default-value "-"))
  (read-introspection-property *wifi* property-name default-value))

(defun access-point-field (property-name &optional (default-value "-"))
  (let ((access-point (read-introspection-property *wifi* 'active-access-point nil)))
    (if access-point
        (read-introspection-property access-point property-name default-value)
        default-value)))

(defun frequency-text ()
  (let ((mhz (wifi-field 'frequency 0)))
    (if (and (numberp mhz) (plusp mhz))
        (format nil "~,3f GHZ" (/ mhz 1000.0))
        "-")))

(defun bitrate-text ()
  (let ((kbit (access-point-field 'max-bitrate 0)))
    (if (and (numberp kbit) (plusp kbit))
        (format nil "~d MB/S" (round kbit 1000))
        "-")))

(defun strength-text ()
  (let ((strength (wifi-field 'strength 0)))
    (if (numberp strength)
        (format nil "~d%" strength)
        "-")))

(defun mode-text ()
  (wifi-mode-name (access-point-field 'mode 0)))

(defun ssid-text ()
  (or (wifi-field 'ssid "") "-"))

(defun mac-text ()
  (or (access-point-field 'bssid "") "-"))

;;;; --- data columns -------------------------------------------------------

(defun field-pairs ()
  `(("CURRENT SSID" . ,(ssid-text))
    ("CURRENT SUBNET" . ,(run-command
                          "ifconfig wlan0 | grep netmask | tr -s ' ' | cut -d ' ' -f 5"))
    ("CURRENT MAC" . ,(mac-text))
    ("OPEN PORTS" . ,(run-command "ss -tln | wc -l"))
    ("TCP CONNECTION" . ,(run-command "ss -tn | wc -l"))
    ("UDP CONNECTION" . ,(run-command "ss -un | wc -l"))
    ("LOCAL IP" . ,(run-command
                    "ip route get 1.1.1.1 | awk '{print $7; exit}'"))
    ("GATEWAY IP" . ,(run-command
                      "ip route | grep default | awk '{print $3; exit}'"))
    ("DNS SERVERS" . ,(run-command
                       "nmcli device show | grep IP4.DNS | tr -s ' ' | cut -d ' ' -f 2 | paste -d ' ' -s"))
    ("LINK QUALITY" . ,(strength-text))
    ("TRANSMIT BYTE" . ,(run-command
                         "ifconfig wlan0 | grep TX | head -n1 | tr -s ' ' | cut -d ' ' -f 7-"))
    ("RECEIVE BYTE" . ,(run-command
                        "ifconfig wlan0 | grep RX | head -n1 | tr -s ' ' | cut -d ' ' -f 7-"))
    ("CURRENT BITRATE" . ,(bitrate-text))
    ("ALT INTERFACE NAME" . ,(run-command
                              "ip a | grep --after-context 4 wlan0 | grep altname | tr -s ' ' | cut -d ' ' -f 3 | head -n2 | paste -d ',' - -"))
    ("FREQUENCY" . ,(frequency-text))
    ("INTERFACE MODE" . ,(mode-text))))

(defun extended-blocks ()
  `(("JOURNAL" . ,(run-command "journalctl -b --grep=network | tail -n 13"))
    ("DEVICES" . ,(run-command "nmcli dev"))
    ("WIFI LIST" . ,(run-command "nmcli dev wifi list | head -n 10"))))

;;;; --- image cycle --------------------------------------------------------

(cffi:defcallback cycle-image-callback :boolean ((data :pointer))
  (funcall (gir:trampoline-get-function data))
  t)

(defun start-image-cycle (picture paths)
  "Swap PICTURE between PATHS every 500 ms, like the AGS interval."
  (let ((index 0))
    (gir:invoke (glib 'timeout-add) 0 500
                (cffi:callback cycle-image-callback)
                (gir:make-trampoline
                 (lambda ()
                   (setf index (mod (1+ index) (length paths)))
                   (call-introspection-method picture 'set-filename
                                              (nth index paths))))
                (cffi:callback gir:destroy-trampoline))))

;;;; --- widgets ------------------------------------------------------------

(defun make-entry (parent entry-name entry-value
                   &key (orientation :vertical) important copyable)
  "NAME: over VALUE, or beside it when ORIENTATION is :horizontal.

Mirrors helper/create-entry-content.tsx. IMPORTANT adds the ornament before
the name; COPYABLE marks the value and copies it on click."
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
      (append-introspection-children value-row value-label))
    row))

(defun make-panel (parent)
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
         (with-introspection-label (title gtk "NETWORK") :halign :start))
        (let ((spacer (with-introspection-box (spacer content gtk) :horizontal)))
          (set-introspection-property spacer 'hexpand t))))
    panel))

(defun make-overlay-entry-box (overlay &key halign valign css-classes spacing
                                            (orientation :horizontal))
  "A box added as a floating child of OVERLAY, positioned by HALIGN/VALIGN."
  (let ((box (with-introspection-box (box overlay gtk) orientation
               :spacing (or spacing 0) :attach nil)))
    (when halign
      (set-introspection-property box 'halign (gir:nget gtk "Align" halign)))
    (when valign
      (set-introspection-property box 'valign (gir:nget gtk "Align" valign)))
    (dolist (css-class css-classes)
      (gir:invoke (box 'add-css-class) css-class))
    (add-introspection-overlay-child overlay box)
    box))

(defun make-card (window)
  (let ((card (with-introspection-box (card window gtk)
                :vertical :css-class "card" :attach :set-child)))
    (with-introspection-properties
        (card :margin-start 12 :margin-end 12
              :margin-top 12 :margin-bottom 12)
      (make-panel card)
      (let ((card-content (with-introspection-box (card-content card gtk)
                            :vertical :css-class "card-content")))
        ;; Cycling noise grid.
        (let ((grid-box (with-introspection-box (grid-box card-content gtk)
                          :horizontal :css-class "mx-2")))
          (gir:invoke (grid-box 'add-css-class) "mt-2")
          (gir:invoke (grid-box 'add-css-class) "min-h-12")
          (let ((picture (make-introspection-picture
                          gtk (first *noise-grid-paths*) :content-fit :fill)))
            (set-introspection-property picture 'halign
                                        (gir:nget gtk "Align" :fill))
            (append-introspection-children grid-box picture)
            (start-image-cycle picture *noise-grid-paths*)))
        ;; Satellite overlay with the field groups.
        (let ((overlay (make-introspection-overlay gtk :css-class "entry")))
          (append-introspection-children card-content overlay)
          (let ((clamp (make-introspection-clamp adw :maximum-size 600
                                                 :css-class "mx-2")))
            (let ((satellite (make-introspection-picture
                              gtk (namestring (merge-pathnames
                                               "ornament/sattelite.png"
                                               *asset-dir*))
                              :content-fit :fill :css-class "min-h-48")))
              (set-introspection-property satellite 'halign
                                          (gir:nget gtk "Align" :fill))
              (set-introspection-property satellite 'can-shrink t)
              (call-introspection-method clamp 'set-child satellite))
            (call-introspection-method overlay 'set-child clamp))
          (let ((top-left (make-overlay-entry-box
                           overlay :halign :start :valign :start
                           :css-classes '("mt-3" "ml-2") :spacing 3
                           :orientation :vertical)))
            (set-introspection-property top-left 'hexpand t)
            (make-entry top-left "CURRENT SSID" (ssid-text)
                        :orientation :horizontal :important t :copyable t)
            (make-entry top-left "CURRENT SUBNET"
                        (run-command "ifconfig wlan0 | grep netmask | tr -s ' ' | cut -d ' ' -f 5")))
          (let ((top-right (make-overlay-entry-box
                            overlay :halign :end :valign :start
                            :css-classes '("mt-3" "mr-2")
                            :orientation :vertical)))
            (set-introspection-property top-right 'hexpand t)
            (make-entry top-right "CURRENT MAC" (mac-text)
                        :orientation :horizontal :important t :copyable t))
          (let ((bottom-right-ports (make-overlay-entry-box
                                     overlay :halign :end :valign :end
                                     :css-classes '("mt-3" "mr-2") :spacing 5)))
            (make-entry bottom-right-ports "OPEN PORTS"
                        (run-command "ss -tln | wc -l") :orientation :horizontal :important t)
            (make-entry bottom-right-ports "TCP CONNECTION"
                        (run-command "ss -tn | wc -l") :orientation :horizontal)
            (make-entry bottom-right-ports "UDP CONNECTION"
                        (run-command "ss -un | wc -l") :orientation :horizontal))
          (let ((bottom-left (make-overlay-entry-box
                              overlay :halign :start :valign :end
                              :css-classes '("mt-3" "ml-2") :spacing 2
                              :orientation :vertical)))
            (make-entry bottom-left "LOCAL IP"
                        (run-command "ip route get 1.1.1.1 | awk '{print $7; exit}'")
                        :orientation :horizontal :important t :copyable t)
            (make-entry bottom-left "GATEWAY IP"
                        (run-command "ip route | grep default | awk '{print $3; exit}'")
                        :orientation :horizontal :important t :copyable t)
            (make-entry bottom-left "DNS SERVERS"
                        (run-command "nmcli device show | grep IP4.DNS | tr -s ' ' | cut -d ' ' -f 2 | paste -d ' ' -s")
                        :orientation :horizontal :copyable t)
            (make-entry bottom-left "LINK QUALITY" (strength-text)
                        :orientation :horizontal))
          (let ((bottom-right-bytes (make-overlay-entry-box
                                     overlay :halign :end :valign :end
                                     :css-classes '("mb-3" "mr-2") :spacing 3)))
            (make-entry bottom-right-bytes "TRANSMIT BYTE"
                        (run-command "ifconfig wlan0 | grep TX | head -n1 | tr -s ' ' | cut -d ' ' -f 7-")
                        :orientation :horizontal)
            (make-entry bottom-right-bytes "RECEIVE BYTE"
                        (run-command "ifconfig wlan0 | grep RX | head -n1 | tr -s ' ' | cut -d ' ' -f 7-")
                        :orientation :horizontal))
          (let ((bottom-right-bitrate (make-overlay-entry-box
                                       overlay :halign :end :valign :end
                                       :css-classes '("mb-6" "mr-2"))))
            (make-entry bottom-right-bitrate "CURRENT BITRATE" (bitrate-text)
                        :orientation :horizontal))
          (let ((top-center (make-overlay-entry-box
                             overlay :halign :center :valign :start
                             :css-classes '("mt-8") :spacing 5)))
            (make-entry top-center "ALT INTERFACE NAME"
                        (run-command "ip a | grep --after-context 4 wlan0 | grep altname | tr -s ' ' | cut -d ' ' -f 3 | head -n2 | paste -d ',' - -")
                        :orientation :horizontal))
          (let ((center-right (make-overlay-entry-box
                               overlay :halign :end :valign :center
                               :css-classes '("mb-12" "mr-2") :spacing 5)))
            (make-entry center-right "FREQUENCY" (frequency-text)
                        :orientation :horizontal :copyable t))
          (let ((center-left (make-overlay-entry-box
                              overlay :halign :start :valign :center
                              :css-classes '("mb-12" "ml-16") :spacing 5)))
            (make-entry center-left "INTERFACE MODE" (mode-text)
                        :orientation :horizontal :copyable t)))
        ;; Extended content: journal, devices, wifi list.
        (let ((extended (with-introspection-box (extended card-content gtk)
                          :horizontal :css-class "extended-content")))
          (set-introspection-property extended 'hexpand nil)
          (set-introspection-property extended 'halign (gir:nget gtk "Align" :fill))
          (let ((scrolled (make-introspection-scrolled-window gtk
                              :min-width 100 :min-height 55)))
            (set-introspection-property scrolled 'hexpand t)
            (append-introspection-children extended scrolled)
            (let ((blocks (with-introspection-box (blocks scrolled gtk)
                            :horizontal :spacing 20 :attach :set-child)))
              (set-introspection-property blocks 'valign
                                          (gir:nget gtk "Align" :start))
              (dolist (pair (extended-blocks))
                (let ((label (with-introspection-label (label gtk (cdr pair))
                               :halign :start)))
                  (set-introspection-property label 'valign
                                              (gir:nget gtk "Align" :start))
                  (append-introspection-children blocks label))))))))
    card))

;;;; --- application --------------------------------------------------------

(define-introspection-application
    (main gtk "org.example.network-card"
     :title "Network card — SBCL + libastal"
     :width 900 :height 620
     :css-file *style-path*)
    (application window)
  (load-introspection-css-data ((gir:invoke (window 'get-display))
                                ".panel-active { min-width: 5px; background-color: #3353F3; }"
                                gtk))
  (make-card window))

(main)
