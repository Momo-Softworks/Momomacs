;;; early-init.el --- Early initialization -*- lexical-binding: t; -*-

;; Increase garbage collection threshold during startup for faster loading
(setq gc-cons-threshold most-positive-fixnum
      gc-cons-percentage 0.6)

;; Restore garbage collection settings after startup
(add-hook 'emacs-startup-hook
          (lambda ()
            (setq gc-cons-threshold (* 16 1024 1024) ; 16MB
                  gc-cons-percentage 0.1)))

;; Disable package.el in favor of Elpaca
(setq package-enable-at-startup nil)

;; Use-package settings
(setq use-package-always-ensure t)

;; Prevent unwanted runtime compilation
(setq native-comp-deferred-compilation-deny-list nil)

;; Suppress compiler warnings
(setq native-comp-async-report-warnings-errors nil
      warning-suppress-log-types '((comp))
      warning-suppress-types '((emacs)))

;; Separate custom file from init.el
(setq custom-file (expand-file-name "custom.el" user-emacs-directory))

(defconst my-on-android (eq system-type 'android))

(when my-on-android
  (let ((termux-bin "/data/data/com.termux/files/usr/bin"))
    ;; Force Emacs to look in Termux bin folder first
    (setq exec-path (cons termux-bin exec-path))
    (setenv "PATH" (concat termux-bin ":" (getenv "PATH")))
    ;; Set Termux bash as the default shell
    (setq explicit-shell-file-name (concat termux-bin "/bash"))))

;; Put GNU Guix profiles on PATH/exec-path even when Emacs is launched from a
;; graphical session (which never sources ~/.bashrc).  Without this, envrc/direnv
;; and Geiser cannot find `guix`, `direnv` or the project's `guile`.
(dolist (guix-bin (list (expand-file-name "~/.config/guix/current/bin")
                        (expand-file-name "~/.guix-profile/bin")))
  (when (file-directory-p guix-bin)
    (add-to-list 'exec-path guix-bin)
    (setenv "PATH" (concat guix-bin path-separator (getenv "PATH")))))

;; EXWM session detection.  The Guix `emacs-exwm' xsession launches
;; `emacs --eval "(cond ((file-exists-p \"~/.exwm\") (load-file \"~/.exwm\"))
;;                      ((not (featurep 'exwm)) (require 'exwm) (exwm-wm-mode) ...))"'.
;; Emacs auto-loads init.el during *normal* startup FIRST, and only afterwards
;; evaluates that `--eval'.  init.el gates the whole EXWM block on EXWM_LAUNCH,
;; so unless we set it here it stays unset during the normal load -- the WM then
;; only came up on a SECOND, full re-load of init.el triggered by ~/.exwm, a
;; fragile pass any earlier startup error (e.g. a bad Org agenda file) aborts,
;; leaving Emacs stuck as a non-WM frame on "Momomacs loaded".
;;
;; Setting EXWM_LAUNCH now, before init.el's normal load, makes that single
;; normal load bring up EXWM.  ~/.exwm's guard (see files/exwm-init.el in the
;; Guix home config) then sees EXWM_LAUNCH already set and does nothing, so
;; there is no second init pass.  Match on the launcher-specific `exwm-wm-mode'
;; token, NOT a bare "exwm" substring, so merely opening a file whose path
;; contains "exwm" (e.g. the exwm.el module) never trips this.
(let ((exwm-session nil))
  (dolist (arg command-line-args)
    (when (and (stringp arg) (string-search "exwm-wm-mode" arg))
      (setq exwm-session t)))
  (when exwm-session
    (setenv "EXWM_LAUNCH" "1")
    ;; A window manager wants no tool/menu/scroll bars.  Suppress them via the
    ;; initial frame parameters (flicker-free, before the first frame) rather
    ;; than the post-hoc `*-mode' toggles ~/.exwm used to run.
    (dolist (param '((tool-bar-lines . 0)
                     (menu-bar-lines . 0)
                     (vertical-scroll-bars . nil)))
      (push param default-frame-alist))))

;;; early-init.el ends here
