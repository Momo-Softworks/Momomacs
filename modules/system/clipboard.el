;;; clipboard.el --- Persist the X CLIPBOARD selection -*- lexical-binding: t; -*-

;;; Commentary:
;; An X11 selection is not storage.  It is a promise by a still-running
;; client to hand over the data when somebody asks for it, so when that
;; client exits the promise dies with it: copy a URL out of LibreWolf,
;; quit LibreWolf, and the clipboard is simply empty.  Full desktops hide
;; this behind a clipboard-manager daemon whose only real job is to hold
;; the selection on behalf of dead applications.
;;
;; Under EXWM, Emacs *is* the session, so it can be that daemon, and the
;; obvious store is the kill-ring -- which means clipboard history is
;; reachable through the tools already bound (`yank-pop', and
;; `consult-yank-from-kill-ring' via the consult module) instead of
;; through some separate popup.
;;
;; Two halves:
;;
;;   Capture  Poll CLIPBOARD; push new text onto the kill-ring.
;;   Rescue   When the owning client vanishes, re-assert ownership from
;;            Emacs so the text outlives the application that produced it.
;;
;; Three details that are easy to get wrong, all verified against the live
;; session rather than assumed:
;;
;; - The poll checks the TIMESTAMP target (a cheap integer) and only
;;   fetches the payload when it changes.  Fetching UTF8_STRING every
;;   second would drag the whole selection across the wire each time --
;;   including multi-megabyte screenshots.
;;
;; - A clipboard holding an image reads as nil for UTF8_STRING while very
;;   much having a live owner (this is the normal state right after `s-s').
;;   Such a selection is left strictly alone: the kill-ring cannot hold it,
;;   and re-owning it would destroy it.
;;
;; - `x-selection-timeout' defaults to 5000 ms.  Inherited by a
;;   once-a-second poll that is a five-second UI stall every time some X
;;   client stops answering selection requests, so the poll rebinds it to
;;   something appropriate for a background check.
;;
;; Note on persistence: the kill-ring deliberately stays in memory only.
;; Adding it to `savehist-additional-variables' would write every password
;; that ever passed through Bitwarden or `pass' to disk in plain text --
;; a bad trade on a machine with no full-disk encryption.  See
;; `momo-clipboard-capture-predicate' to filter captures instead.

;;; Code:

(defgroup momo-clipboard nil
  "Persist the X CLIPBOARD selection across application exits."
  :group 'convenience
  :prefix "momo-clipboard-")

(defcustom momo-clipboard-poll-interval 1.0
  "Seconds between CLIPBOARD polls."
  :type 'number
  :group 'momo-clipboard)

(defcustom momo-clipboard-selection-timeout 200
  "Value to bind `x-selection-timeout' to (milliseconds) while polling.
The global default is far too long for a repeating background check:
an unresponsive X client would stall Emacs for its full duration on
every tick."
  :type 'integer
  :group 'momo-clipboard)

(defcustom momo-clipboard-max-size 100000
  "Longest clipboard text to capture, in characters.
Guards the kill-ring against someone copying an entire file."
  :type 'integer
  :group 'momo-clipboard)

(defcustom momo-clipboard-capture-predicate nil
  "When non-nil, a function called with the clipboard text.
Capture happens only if it returns non-nil.  Use this to keep
short-lived secrets out of the kill-ring, e.g. by rejecting text
that arrives while a password manager has focus."
  :type '(choice (const :tag "Capture everything" nil) function)
  :group 'momo-clipboard)

(defvar momo/clipboard--last nil
  "Most recent clipboard text Emacs has captured.")

(defvar momo/clipboard--last-timestamp nil
  "TIMESTAMP of the selection at the last poll, to detect changes.")

(defvar momo/clipboard--timer nil
  "Repeating timer running `momo/clipboard--poll'.")

(defun momo/clipboard--get (target)
  "Read TARGET from the CLIPBOARD selection, or nil if unavailable.
Any error, and any wait longer than `momo-clipboard-selection-timeout',
yields nil rather than propagating into the timer."
  (let ((x-selection-timeout momo-clipboard-selection-timeout))
    (ignore-errors (gui-get-selection 'CLIPBOARD target))))

(defun momo/clipboard--capture-p (text)
  "Return non-nil if TEXT should be pushed onto the kill-ring."
  (and (stringp text)
       (not (string-empty-p text))
       (<= (length text) momo-clipboard-max-size)
       (not (equal text momo/clipboard--last))
       (or (null momo-clipboard-capture-predicate)
           (funcall momo-clipboard-capture-predicate text))))

(defun momo/clipboard--poll ()
  "Capture new clipboard text; re-own the selection if its client died."
  (let ((timestamp (momo/clipboard--get 'TIMESTAMP)))
    (cond
     ;; Nobody owns CLIPBOARD.  Either nothing was ever copied, or -- the
     ;; case this module exists for -- the client that owned it has exited.
     ;; Re-assert ownership so the last text we saw stays available.
     ((null timestamp)
      (when momo/clipboard--last
        (setq momo/clipboard--last-timestamp nil)
        (ignore-errors
          (gui-set-selection 'CLIPBOARD momo/clipboard--last))))
     ;; Unchanged since the last tick: cheap exit, no payload fetched.
     ((equal timestamp momo/clipboard--last-timestamp) nil)
     (t
      (setq momo/clipboard--last-timestamp timestamp)
      (let ((text (momo/clipboard--get 'UTF8_STRING)))
        ;; nil here means a live owner holding non-text content (an image
        ;; from a screenshot, most often).  Not ours to touch.
        (when (momo/clipboard--capture-p text)
          ;; Drop the `foreign-selection' property Emacs tags incoming
          ;; selection data with, so the kill-ring holds plain strings.
          (setq momo/clipboard--last (substring-no-properties text))
          (kill-new momo/clipboard--last)))))))

;;;###autoload
(define-minor-mode momo/clipboard-persist-mode
  "Keep X CLIPBOARD contents alive after the owning application exits.
Captured text lands in the kill-ring, so `yank-pop' doubles as the
clipboard history."
  :global t
  :group 'momo-clipboard
  (when (timerp momo/clipboard--timer)
    (cancel-timer momo/clipboard--timer)
    (setq momo/clipboard--timer nil))
  (when momo/clipboard-persist-mode
    (setq momo/clipboard--timer
          (run-with-timer momo-clipboard-poll-interval
                          momo-clipboard-poll-interval
                          #'momo/clipboard--poll))))

;; Enabled on load, as the notifications module does with `ednc-mode'.  This
;; file is only loaded when Emacs is the window manager (see the EXWM_LAUNCH
;; gate in init.el), which is exactly when there is no other clipboard manager.
(momo/clipboard-persist-mode 1)

(provide 'clipboard)
;;; clipboard.el ends here
