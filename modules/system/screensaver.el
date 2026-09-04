;;; screensaver.el --- Idle auto-lock and screensaver inhibition -*- lexical-binding: t; -*-

;;; Commentary:
;; Two gaps that only exist because Emacs is the window manager, closed
;; together because each is the other's missing half.
;;
;; Idle locking.  The obvious implementation, `run-with-idle-timer' over
;; `current-idle-time', is wrong under EXWM and dangerously so: Emacs
;; counts itself idle whenever it is not receiving events, and a focused
;; X client -- a browser, a game, a video -- receives them instead.  Emacs
;; therefore looks maximally idle at exactly the moments the user is most
;; active, and the screen would lock while they were typing.  The right
;; clock is the X server's own XScreenSaver idle counter, which counts
;; input to every client regardless of focus; `xssstate -i' reports it.
;;
;; Inhibition.  Nothing on this session bus owned
;; `org.freedesktop.ScreenSaver', so the standard "don't blank the screen,
;; I am playing a video" call that LibreWolf and friends make was landing
;; nowhere.  On a full desktop the screensaver itself owns that name.
;; Here Emacs owns it -- exactly as it already owns
;; `org.freedesktop.Notifications' through ednc -- and honours it by
;; suppressing the idle lock above while any inhibitor is held.
;;
;; Applications do crash without calling UnInhibit, which on a naive
;; implementation means the screen never locks again.  Each cookie is
;; therefore recorded against its caller's unique bus name, and a
;; NameOwnerChanged watch drops every cookie belonging to a client that
;; disappears.
;;
;; The locker itself stays an external, setuid program (slock, from
;; %desktop-services).  That separation is deliberate and should not be
;; "simplified" into Emacs: if Emacs hangs or is killed, the lock has to
;; survive it.  This module decides *when* to lock; slock is *what* locks.

;;; Code:

(require 'dbus)

(defgroup momo-screensaver nil
  "Idle auto-lock and org.freedesktop.ScreenSaver inhibition."
  :group 'convenience
  :prefix "momo-screensaver-")

(defcustom momo-screensaver-lock-command "slock"
  "Program run to lock the screen.
Kept external on purpose -- see this file's Commentary."
  :type 'string
  :group 'momo-screensaver)

(defcustom momo-screensaver-idle-seconds 600
  "Seconds of X-server idleness before the screen locks."
  :type 'integer
  :group 'momo-screensaver)

(defcustom momo-screensaver-poll-interval 30
  "Seconds between idle checks.
This bounds how far past `momo-screensaver-idle-seconds' the lock can
be late, so there is no reason to make it small."
  :type 'integer
  :group 'momo-screensaver)

(defconst momo/screensaver--service "org.freedesktop.ScreenSaver")
(defconst momo/screensaver--interface "org.freedesktop.ScreenSaver")

(defconst momo/screensaver--paths
  '("/org/freedesktop/ScreenSaver" "/ScreenSaver")
  "Object paths to answer on.
Both are in active use: the specified path and the short one that
several toolkits send to instead.")

(defvar momo/screensaver--inhibitors (make-hash-table :test #'eql)
  "Cookie -> (SENDER APPLICATION . REASON) for each held inhibition.")

(defvar momo/screensaver--next-cookie 1
  "Counter handing out inhibition cookies.")

(defvar momo/screensaver--armed t
  "Non-nil when the next idle timeout should fire a lock.
Cleared after locking, set again once the user returns, so one idle
period produces exactly one lock.")

(defvar momo/screensaver--lock-process nil
  "Process object of the running locker, if any.")

(defvar momo/screensaver--timer nil
  "Repeating timer running `momo/screensaver--poll'.")

(defvar momo/screensaver--registrations nil
  "D-Bus objects to unregister when the mode is disabled.")

;;;; Locking

(defun momo/screensaver--locked-p ()
  "Return non-nil while the locker is running."
  (process-live-p momo/screensaver--lock-process))

;;;###autoload
(defun momo/screensaver-lock ()
  "Lock the screen with `momo-screensaver-lock-command'.
Does nothing if the locker is already up, so repeated calls -- from a
keybinding pressed twice, or the idle poll -- cannot stack lockers."
  (interactive)
  (unless (momo/screensaver--locked-p)
    (if-let* ((program (executable-find momo-screensaver-lock-command)))
        (setq momo/screensaver--lock-process
              (start-process "screen-locker" nil program))
      (user-error "Screen locker %S not found on PATH"
                  momo-screensaver-lock-command))))

;;;; Idle detection

(defun momo/screensaver--x-idle-seconds ()
  "Return X server idle time in seconds, or nil if unavailable.
Reads the XScreenSaver counter via `xssstate -i', which reports
milliseconds.  See the Commentary for why `current-idle-time' is not
usable here."
  (when-let* ((program (executable-find "xssstate")))
    (with-temp-buffer
      (when (zerop (call-process program nil t nil "-i"))
        (let ((raw (string-trim (buffer-string))))
          (when (string-match-p "\\`[0-9]+\\'" raw)
            (/ (string-to-number raw) 1000.0)))))))

(defun momo/screensaver--poll ()
  "Lock the screen once the idle threshold passes with no inhibitor held."
  (when-let* ((idle (momo/screensaver--x-idle-seconds)))
    (if (< idle momo-screensaver-idle-seconds)
        ;; The user is back (or never left).  Re-arm for the next period.
        (setq momo/screensaver--armed t)
      (when (and momo/screensaver--armed
                 (zerop (hash-table-count momo/screensaver--inhibitors))
                 (not (momo/screensaver--locked-p)))
        (setq momo/screensaver--armed nil)
        (momo/screensaver-lock)))))

;;;; org.freedesktop.ScreenSaver

(defun momo/screensaver--sender ()
  "Unique bus name of the client whose call is being handled, or nil."
  (let ((event last-input-event))
    (and (consp event)
         (ignore-errors (dbus-event-service-name event)))))

(defun momo/screensaver--inhibit (application reason)
  "Register an inhibition from APPLICATION for REASON; return its cookie."
  (let ((cookie momo/screensaver--next-cookie))
    (setq momo/screensaver--next-cookie (1+ cookie))
    (puthash cookie
             (cons (momo/screensaver--sender) (cons application reason))
             momo/screensaver--inhibitors)
    (list :uint32 cookie)))

(defun momo/screensaver--uninhibit (cookie)
  "Drop the inhibition identified by COOKIE."
  (remhash cookie momo/screensaver--inhibitors)
  :ignore)

(defun momo/screensaver--get-active ()
  "Return whether the screen is currently locked."
  (list :boolean (and (momo/screensaver--locked-p) t)))

(defun momo/screensaver--simulate-user-activity ()
  "Re-arm the idle lock.
Note this cannot actually rewind the X server's idle counter, so it
only defers a lock that has not fired yet."
  (setq momo/screensaver--armed t)
  :ignore)

(defun momo/screensaver--name-owner-changed (name old new)
  "Drop inhibitions held by NAME when it leaves the bus.
OLD and NEW are the previous and current owners; an empty NEW means the
client is gone -- which is how a crashed application that never called
UnInhibit stops inhibiting the lock forever."
  (ignore old)
  (when (and (stringp new) (string-empty-p new))
    (let (stale)
      (maphash (lambda (cookie entry)
                 (when (equal (car entry) name)
                   (push cookie stale)))
               momo/screensaver--inhibitors)
      (dolist (cookie stale)
        (remhash cookie momo/screensaver--inhibitors)))))

(defun momo/screensaver--register ()
  "Claim `org.freedesktop.ScreenSaver' and register its methods."
  (setq momo/screensaver--registrations nil)
  (dolist (path momo/screensaver--paths)
    (dolist (spec `(("Inhibit" ,#'momo/screensaver--inhibit)
                    ("UnInhibit" ,#'momo/screensaver--uninhibit)
                    ("GetActive" ,#'momo/screensaver--get-active)
                    ("SimulateUserActivity"
                     ,#'momo/screensaver--simulate-user-activity)))
      (push (dbus-register-method :session
                                  momo/screensaver--service
                                  path
                                  momo/screensaver--interface
                                  (car spec)
                                  (cadr spec))
            momo/screensaver--registrations)))
  (push (dbus-register-signal :session
                              dbus-service-dbus
                              dbus-path-dbus
                              dbus-interface-dbus
                              "NameOwnerChanged"
                              #'momo/screensaver--name-owner-changed)
        momo/screensaver--registrations))

(defun momo/screensaver--unregister ()
  "Release the bus name and drop every registration."
  (mapc #'dbus-unregister-object momo/screensaver--registrations)
  (setq momo/screensaver--registrations nil)
  (ignore-errors
    (dbus-unregister-service :session momo/screensaver--service))
  (clrhash momo/screensaver--inhibitors))

;;;; Entry point

;;;###autoload
(define-minor-mode momo/screensaver-mode
  "Auto-lock on X idleness and answer screensaver-inhibition requests."
  :global t
  :group 'momo-screensaver
  (when (timerp momo/screensaver--timer)
    (cancel-timer momo/screensaver--timer)
    (setq momo/screensaver--timer nil))
  (momo/screensaver--unregister)
  (when momo/screensaver-mode
    (momo/screensaver--register)
    (setq momo/screensaver--armed t
          momo/screensaver--timer
          (run-with-timer momo-screensaver-poll-interval
                          momo-screensaver-poll-interval
                          #'momo/screensaver--poll))))

(defun momo/screensaver-list-inhibitors ()
  "Report who is currently holding the screen lock off."
  (interactive)
  (if (zerop (hash-table-count momo/screensaver--inhibitors))
      (message "No screensaver inhibitors held")
    (let (lines)
      (maphash (lambda (cookie entry)
                 (push (format "  [%d] %s: %s  (%s)"
                               cookie (cadr entry) (cddr entry)
                               (or (car entry) "unknown sender"))
                       lines))
               momo/screensaver--inhibitors)
      (message "Screensaver inhibited by:\n%s"
               (string-join (nreverse lines) "\n")))))

;; Enabled on load, as the notifications module does with `ednc-mode'.  Only
;; loaded when Emacs is the window manager (the EXWM_LAUNCH gate in init.el),
;; so a plain Emacs or the --fg-daemon never claims the bus name or locks.
(momo/screensaver-mode 1)

(provide 'screensaver)
;;; screensaver.el ends here
