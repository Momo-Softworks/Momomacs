;;; momomacs/services/dired-file-picker.scm --- Dired as the XDG file picker.
;;;
;;; When an X/Wayland app asks the desktop to open or save a file,
;;; xdg-desktop-portal routes the FileChooser portal to
;;; xdg-desktop-portal-termfilechooser, whose "cmd" is the wrapper script
;;; generated here.  The wrapper hands the portal's arguments to
;;; `momo/portal-file-pick' (Momomacs' config/dired-file-picker.el) over a
;;; running Emacs server, which opens a full-frame Dirvish session to pick
;;; from and writes the chosen path(s) back to the portal's output file.
;;;
;;; When no Emacs server is reachable at the configured socket, the wrapper
;;; falls back to a plain `zenity --file-selection' dialog (when fallback?
;;; is enabled), rather than leaving the desktop's file dialog hang or fail
;;; silently the moment Emacs isn't running.
;;;
;;; Every OTHER xdg-desktop-portal request keeps going to
;;; default-portal (e.g. "kde") — only FileChooser is routed here.

(define-module (momomacs services dired-file-picker)
  #:use-module (gnu home services)
  #:use-module (gnu packages)
  #:use-module (gnu services)
  #:use-module (guix gexp)
  #:use-module (guix records)
  #:export (momomacs-dired-file-picker-configuration
            momomacs-dired-file-picker-configuration?
            momomacs-dired-file-picker-configuration-emacs
            momomacs-dired-file-picker-configuration-socket-name
            momomacs-dired-file-picker-configuration-default-portal
            momomacs-dired-file-picker-configuration-fallback?
            home-dired-file-picker-service-type))

(define-record-type* <momomacs-dired-file-picker-configuration>
  momomacs-dired-file-picker-configuration
  make-momomacs-dired-file-picker-configuration
  momomacs-dired-file-picker-configuration?
  ;; The Emacs package providing emacsclient; must be the same Emacs the
  ;; running server actually is, so the client/server protocol matches.
  (emacs momomacs-dired-file-picker-configuration-emacs
         (default (specification->package "emacs")))
  ;; Matches the --socket-name / `server-name' the Emacs server was
  ;; started with (default "server").  $XDG_RUNTIME_DIR/emacs/<name> is
  ;; where `server-start' actually places the socket.
  (socket-name momomacs-dired-file-picker-configuration-socket-name
               (default "server"))
  ;; Every portal request other than FileChooser keeps using this backend.
  (default-portal momomacs-dired-file-picker-configuration-default-portal
                  (default "kde"))
  ;; Fall back to a plain zenity GTK file dialog when no Emacs server is
  ;; reachable, instead of leaving the portal call to fail silently.
  (fallback? momomacs-dired-file-picker-configuration-fallback?
             (default #t)))

(define (dired-portal-wrapper-gexp emacs socket-name zenity fallback?)
  "The wrapper script body: probe the Emacs server socket, dispatch to
emacsclient when it's there, otherwise either the zenity fallback or a
clean empty-output cancel, depending on FALLBACK?."
  (define common-bindings
    #~(let* ((args (cdr (command-line)))
             (arg (lambda (i) (if (> (length args) i) (list-ref args i) "")))
             (multiple (arg 0)) (directory (arg 1)) (save (arg 2))
             (path (arg 3)) (out (arg 4))
             (form (string-append
                    "(momo/portal-file-pick"
                    " " (elisp-string multiple)
                    " " (elisp-string directory)
                    " " (elisp-string save)
                    " " (elisp-string path)
                    " " (elisp-string out) ")"))
             (runtime (or (getenv "XDG_RUNTIME_DIR")
                          (string-append "/run/user/" (number->string (getuid)))))
             (sock (string-append runtime "/emacs/" #$socket-name)))
        (if (file-exists? sock)
            (execl #$(file-append emacs "/bin/emacsclient")
                   "emacsclient" "--socket-name" sock "-e" form)
            #$(if fallback?
                  #~(zenity-fallback multiple directory save path out)
                  #~(begin
                      ;; No Emacs server and no fallback configured: write an
                      ;; empty result so the portal reads a clean cancel
                      ;; rather than hanging or erroring.
                      (call-with-output-file out (lambda (p) #t))
                      (exit 0))))))
  (if fallback?
      #~(begin
          (use-modules (ice-9 popen) (ice-9 rdelim))

          ;; Guile's own string writer already produces Elisp-compatible
          ;; string quoting (same \" / \\ escaping rules the reader on the
          ;; other end expects), so there is no need for a hand-rolled
          ;; character-by-character escaper.
          (define (elisp-string s)
            (call-with-output-string (lambda (port) (write s port))))

          (define (zenity-fallback multiple directory save path out)
            (let* ((zenity-args
                    (append (list "--file-selection")
                            (if (string=? directory "1") (list "--directory") '())
                            (if (string=? multiple "1")
                                (list "--multiple" "--separator=\n")
                                '())
                            (if (string=? save "1")
                                (list "--save" "--confirm-overwrite")
                                '())
                            (if (and path (not (string-null? path)))
                                (list (string-append "--filename=" path))
                                '())))
                   (cmd (cons #$(file-append zenity "/bin/zenity") zenity-args))
                   (port (apply open-pipe* OPEN_READ cmd)))
              (let loop ((line (read-line port)) (lines '()))
                (if (eof-object? line)
                    (let ((status (status:exit-val (close-pipe port))))
                      (call-with-output-file out
                        (lambda (p)
                          ;; A non-zero exit is zenity's own cancel; leave OUT
                          ;; empty, same convention as an Emacs-side cancel.
                          (when (and status (zero? status))
                            (for-each (lambda (l) (display l p) (newline p))
                                      (reverse lines))))))
                    (loop (read-line port) (cons line lines))))))

          #$common-bindings)
      #~(begin
          (define (elisp-string s)
            (call-with-output-string (lambda (port) (write s port))))
          #$common-bindings)))

(define (dired-portal-wrapper config)
  (let ((emacs (momomacs-dired-file-picker-configuration-emacs config))
        (socket-name (momomacs-dired-file-picker-configuration-socket-name config))
        (fallback? (momomacs-dired-file-picker-configuration-fallback? config))
        (zenity (specification->package "zenity")))
    (program-file "dired-portal-wrapper"
                  (dired-portal-wrapper-gexp emacs socket-name zenity fallback?))))

(define (dired-portal-termfilechooser-config config)
  (mixed-text-file
   "termfilechooser-config"
   "[filechooser]\n"
   "cmd=" (dired-portal-wrapper config) "\n"
   "default_dir=$HOME\n"
   ;; The wrapper writes the save target itself; don't pre-create a help file.
   "create_help_file=0\n"
   "open_mode=suggested\n"
   "save_mode=suggested\n"))

(define (dired-portal-portals-conf config)
  ;; Route ONLY the FileChooser portal to termfilechooser; every other
  ;; portal keeps using default-portal.
  (plain-file
   "portals.conf"
   (string-append
    "[preferred]\n"
    "default=" (momomacs-dired-file-picker-configuration-default-portal config) "\n"
    "org.freedesktop.impl.portal.FileChooser=termfilechooser\n")))

(define (dired-file-picker-profile-packages config)
  (append (list (specification->package "xdg-desktop-portal-termfilechooser"))
          (if (momomacs-dired-file-picker-configuration-fallback? config)
              (list (specification->package "zenity"))
              '())))

(define (dired-file-picker-xdg-files config)
  `(("xdg-desktop-portal/portals.conf"
     ,(dired-portal-portals-conf config))
    ("xdg-desktop-portal-termfilechooser/config"
     ,(dired-portal-termfilechooser-config config))))

(define home-dired-file-picker-service-type
  (service-type
   (name 'home-dired-file-picker)
   (extensions
    (list (service-extension home-profile-service-type
                             dired-file-picker-profile-packages)
          (service-extension home-xdg-configuration-files-service-type
                             dired-file-picker-xdg-files)))
   (default-value (momomacs-dired-file-picker-configuration))
   (description
    "Route the xdg-desktop-portal FileChooser portal to a Dired/Dirvish
session in a running Emacs server (via
xdg-desktop-portal-termfilechooser), with an optional zenity fallback for
when no Emacs server is reachable.")))
