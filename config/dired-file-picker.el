;;; dired-file-picker.el --- Dirvish as the XDG desktop file picker -*- lexical-binding: t; -*-

;;; Commentary:

;; When an X application (LibreWolf, Signal, ...) asks the desktop to "open"
;; or "save" a file, xdg-desktop-portal routes the FileChooser portal to
;; xdg-desktop-portal-termfilechooser, whose wrapper calls
;; `momo/portal-file-pick' over the Emacs server (see the Guix Home `home-dired-file-picker-service-type', in the
;; momomacs Guix channel's (momomacs services dired-file-picker) module).  For open/multi/directory dialogs this opens a
;; full-frame Dirvish session — a live file browser with a preview pane on the
;; right that updates as point moves — blocks until you choose, and writes the
;; selected absolute path(s) to the portal's output file.  Save dialogs use a
;; plain `read-file-name' minibuffer prompt.
;;
;; Dirvish is the framework's global Dired override (see
;; modules/file-handling/dirvish.el), so the session reuses the same navigation,
;; preview, and buffer machinery Dired browsing already uses.  Entering a
;; directory reuses the session in place, so there is no stray-buffer churn.
;;
;; Robustness: the picker's selection keys live in the focused Dired pane, so if
;; you wander off (switch buffers) the recursive edit is still running.  Global
;; escape hatches, active only while a pick is in progress, cover that:
;;
;;   C-c C-k   cancel the picker  (works from ANY buffer)
;;   C-c C-p   jump back to the picker's pane
;;
;; and the built-in C-] (`abort-recursive-edit') tears the picker down cleanly
;; from anywhere.  To keep you from wandering off by accident, every Dired
;; file-visiting command is remapped so it either enters a directory or picks a
;; file — nothing opens a stray buffer.
;;
;; Keys inside the picker pane (see the header line):
;;   C-c C-c / RET / l   confirm the selection (RET/l enter directories)
;;   C-c C-k / q         cancel
;; Mark several files with `m' when multiple selection is allowed (marks apply
;; to the current directory only — navigating away clears them).

;;; Code:

(require 'cl-lib)
(require 'dired)
(require 'server)

;; Dirvish is the framework's global Dired override; it is required lazily when
;; a pick actually runs (see `momo/portal--pick-dired').  Declare what we use so
;; the byte-compiler knows these functions exist and, crucially, binds
;; `dirvish-reuse-session' DYNAMICALLY rather than lexically (a lexical binding
;; would silently fail to override Dirvish's behavior).
(declare-function dirvish "dirvish" (&optional path))
(declare-function dirvish-quit "dirvish" ())
(declare-function dirvish-curr "dirvish" ())
(defvar dirvish-reuse-session)

(cl-defstruct (momo/portal--state
               (:constructor momo/portal--make-state))
  "State shared by the Dired panes belonging to one picker invocation."
  result
  status
  want-directory
  want-multiple
  buffer)

(defvar-local momo/portal--current-state nil
  "State object for the picker active in the current Dired pane.")

(defvar momo/portal--active-state nil
  "State of the pick currently in progress, or nil.
Global (unlike `momo/portal--current-state') so the global escape commands
can cancel or return to the picker from any buffer, not just its Dired pane,
and so the Dirvish setup hook knows a pick is active.")

(defvar momo/portal-mode-map)

(defun momo/portal--emit (out paths)
  "Write PATHS (a list of absolute filenames) to OUT, one per line.
An empty list produces an empty file, which the portal reads as a cancel."
  (with-temp-file out
    (dolist (p paths)
      (when (and p (stringp p) (not (string-empty-p p)))
        (insert (expand-file-name p) "\n")))))

(defun momo/portal--confirm ()
  "Confirm the current Dired selection and leave the picker.
With no valid selection this signals a `user-error', which the picker's
command loop simply reports — you stay in the picker and can retry."
  (interactive)
  (let* ((state (or momo/portal--current-state
                    (user-error "No file picker is active in this buffer")))
         (sel (cond
               ;; Directory mode returns the directory being browsed.  To pick
               ;; a subdirectory, navigate into it first, then confirm.
               ((momo/portal--state-want-directory state)
                (list (dired-current-directory)))
               ((momo/portal--state-want-multiple state)
                (ignore-errors (dired-get-marked-files)))
               (t
                (let ((f (dired-get-filename nil t)))
                  (and f (list f)))))))
    (unless (and sel (car sel))
      (user-error "Nothing selected — put point on a file, or mark files with %s"
                  (substitute-command-keys "\\[dired-mark]")))
    (setf (momo/portal--state-result state) sel
          (momo/portal--state-status state) 'ok)
    (exit-recursive-edit)))

(defun momo/portal-cancel ()
  "Abort the active picker without selecting anything.
Bound both in the picker pane and globally (while a pick is in progress),
so it works from whatever buffer you have wandered into."
  (interactive)
  (let ((state (or momo/portal--active-state
                   (user-error "No file picker is active"))))
    (setf (momo/portal--state-result state) nil
          (momo/portal--state-status state) 'cancel)
    (exit-recursive-edit)))

(defun momo/portal-return-to-picker ()
  "Return point to the active picker's Dired pane."
  (interactive)
  (let ((buf (and momo/portal--active-state
                  (momo/portal--state-buffer momo/portal--active-state))))
    (if (buffer-live-p buf)
        (progn (pop-to-buffer buf)
               (select-frame-set-input-focus (selected-frame)))
      (user-error "No file picker is active"))))

(defun momo/portal--ret ()
  "RET/l in the picker: enter directories, pick files.
File-visiting Dired commands are remapped here so nothing can open a stray
buffer and strand the picker."
  (interactive)
  (let ((state (or momo/portal--current-state
                   (user-error "No file picker is active in this buffer")))
        (file (ignore-errors (dired-get-file-for-visit))))
    (cond
     ;; Enter the directory in place.  `dired-find-file' is remapped to this
     ;; command as a *key*, but a direct funcall is not remapped, so this runs
     ;; Dirvish's advised finder and reuses the session (preview follows).
     ((and file (file-directory-p file))
      (dired-find-file)
      ;; `dirvish-setup-hook' re-attaches asynchronously; do it now too so the
      ;; picker keys are live immediately in the entered pane.
      (with-current-buffer (window-buffer (selected-window))
        (momo/portal--attach)))
     ;; Directory mode only returns the directory being browsed, via confirm.
     ((momo/portal--state-want-directory state)
      (user-error "Navigate into a directory, then confirm"))
     (file
      (setf (momo/portal--state-result state) (list file)
            (momo/portal--state-status state) 'ok)
      (exit-recursive-edit))
     (t (user-error "No file at point")))))

(defvar momo/portal-mode-map
  (let ((m (make-sparse-keymap)))
    (define-key m (kbd "C-c C-c") #'momo/portal--confirm)
    (define-key m (kbd "C-c C-k") #'momo/portal-cancel)
    (define-key m (kbd "q") #'momo/portal-cancel)
    (define-key m (kbd "l") #'momo/portal--ret)
    (define-key m (kbd "RET") #'momo/portal--ret)
    (define-key m (kbd "<return>") #'momo/portal--ret)
    ;; Containment: every command that would visit a file/dir in a buffer is
    ;; routed to `momo/portal--ret' (enter-dir-or-pick), so no key strands the
    ;; picker by opening a stray buffer.  Remaps catch these even when they are
    ;; bound in the Dired/Dirvish major-mode map.
    (dolist (cmd '(dired-find-file
                   dired-find-file-other-window
                   dired-display-file
                   dired-view-file
                   dired-find-alternate-file
                   dired-mouse-find-file
                   dired-mouse-find-file-other-window))
      (define-key m (vector 'remap cmd) #'momo/portal--ret))
    m)
  "Keymap active in the transient Dired file-picker pane.")

(define-minor-mode momo/portal-mode
  "Transient mode while a Dired/Dirvish pane serves as the XDG file picker.
Provides the base picker bindings; `momo/portal--meow-override' layers a copy
over Meow's state maps so single-key bindings win over modal editing."
  :lighter " Pick"
  :keymap momo/portal-mode-map)

(defun momo/portal--meow-override ()
  "Make the picker map win over Meow's NORMAL/MOTION keymaps in this buffer.
Dirvish panes are Dired-derived and Meow drops them into MOTION state, whose
minor-mode state maps would otherwise shadow the picker's single-key bindings.
Mirrors the framework's packwiz integration (see
modules/gaming/packwiz.el)."
  (when (featurep 'meow)
    (dolist (pair (list (cons 'meow-motion-mode (bound-and-true-p meow-motion-keymap))
                        (cons 'meow-normal-mode (bound-and-true-p meow-normal-keymap))))
      (let ((map (copy-keymap momo/portal-mode-map)))
        (when (cdr pair) (set-keymap-parent map (cdr pair)))
        (setq-local minor-mode-overriding-map-alist
                    (cons (cons (car pair) map)
                          (assq-delete-all (car pair)
                                           minor-mode-overriding-map-alist)))))))

(defun momo/portal--header (state)
  "The picker key-hint string for STATE (shown in the echo area)."
  (substitute-command-keys
   (concat
    "File picker — "
    (cond ((momo/portal--state-want-directory state)
           "choose a DIRECTORY.  ")
          ((momo/portal--state-want-multiple state)
           "mark files with \\[dired-mark], then confirm.  ")
          (t "put point on a file.  "))
    "\\[momo/portal--confirm] confirm   \\[momo/portal-cancel] cancel"
    "   (C-c C-p returns here from elsewhere)")))

(defun momo/portal--attach ()
  "Turn the current Dirvish/Dired pane into the picker pane.
Run from `dirvish-setup-hook' (which fires for every session pane — the root
and each directory entered, including up-navigation — but not preview buffers)
and explicitly for the initial pane.  Idempotent, and a no-op unless a pick is
active.  Dirvish owns the header line, so the key hints are announced once in
the echo area (see `momo/portal--pick-dired') rather than set here."
  (when (and momo/portal--active-state
             (derived-mode-p 'dired-mode))
    (let ((state momo/portal--active-state))
      (setq momo/portal--current-state state)
      (setf (momo/portal--state-buffer state) (current-buffer))
      (momo/portal-mode 1)
      (momo/portal--meow-override))))

(defun momo/portal--pick-dired (startdir multiple directory out)
  "Run the interactive Dirvish picker rooted at STARTDIR and emit to OUT.
MULTIPLE and DIRECTORY are booleans describing the requested selection."
  (require 'dirvish)
  (let* ((wconf (current-window-configuration))
         (state (momo/portal--make-state
                 :want-directory directory
                 :want-multiple multiple)))
    (setq momo/portal--active-state state)
    (momo/portal-global-mode 1)
    ;; `dirvish-setup-hook' fires (0-arg) for every session pane Dirvish builds
    ;; — the root and each directory entered, including up-navigation — but not
    ;; preview buffers (those use `dirvish-preview-setup-hook').  It is the
    ;; correct per-pane attach point.  NOT `dirvish-find-entry-hook', which is a
    ;; preemptive 2-arg pre-open hook.
    (add-hook 'dirvish-setup-hook #'momo/portal--attach)
    (unwind-protect
        (progn
          ;; A dedicated, non-reused full-frame session so an existing Dirvish
          ;; session Samuel is browsing is never hijacked as the picker.
          (let ((dirvish-reuse-session nil))
            (dirvish startdir))
          ;; Attach the initial pane synchronously (the setup hook is async),
          ;; then announce the keys in the echo area (Dirvish owns the header).
          (with-current-buffer (window-buffer (selected-window))
            (momo/portal--attach))
          (message "%s" (momo/portal--header state))
          (select-frame-set-input-focus (selected-frame))
          ;; Re-enter the command loop; returns when confirm/cancel fires.
          (recursive-edit))
      ;; Teardown runs on EVERY exit path — confirm, cancel, C-g, or
      ;; abort-recursive-edit.  Chosen paths live in STATE, so tearing the
      ;; session down here does not lose them.
      (remove-hook 'dirvish-setup-hook #'momo/portal--attach)
      (momo/portal-global-mode -1)
      (setq momo/portal--active-state nil)
      ;; `dirvish-quit' restores the pre-session window layout; forcing
      ;; `dirvish-reuse-session' nil makes it kill the session's Dired buffers
      ;; rather than burying them, so no picker pane lingers.  If the session is
      ;; already gone, fall back to restoring the saved window configuration.
      (if (dirvish-curr)
          (let ((dirvish-reuse-session nil))
            (dirvish-quit))
        (set-window-configuration wconf)))
    ;; Reached only on a normal (non-quit) exit; the C-g / abort path is
    ;; emitted as a cancel by `momo/portal-file-pick's quit handler.
    (momo/portal--emit
     out
     (when (eq (momo/portal--state-status state) 'ok)
       (momo/portal--state-result state)))))

(defvar momo/portal-global-map
  (let ((m (make-sparse-keymap)))
    (define-key m (kbd "C-c C-k") #'momo/portal-cancel)
    (define-key m (kbd "C-c C-p") #'momo/portal-return-to-picker)
    m)
  "Escape hatches available in any buffer while a pick is in progress.")

(define-minor-mode momo/portal-global-mode
  "Global escape hatches active only while an XDG file picker is running.
Lets you cancel or jump back to the picker after focus has wandered to
another buffer, which the pane-local picker map cannot reach."
  :global t
  :group 'dired
  :keymap momo/portal-global-map)

;;;###autoload
(defun momo/portal-file-pick (multiple directory save path out)
  "Entry point for xdg-desktop-portal-termfilechooser.
MULTIPLE, DIRECTORY and SAVE are the portal's \"1\"/\"0\" flag strings.
PATH is the suggested path; OUT is the file to write chosen paths into.
Always writes OUT (empty on cancel) so the portal never blocks."
  (let* ((multiple (string= multiple "1"))
         (directory (string= directory "1"))
         (save (string= save "1"))
         (path (if (and path (not (string-empty-p path)))
                   (expand-file-name path)
                 (expand-file-name "~/")))
         (startdir (if (file-directory-p path)
                       (file-name-as-directory path)
                     (or (file-name-directory path) (expand-file-name "~/")))))
    (select-frame-set-input-focus (selected-frame))
    (condition-case nil
        (if save
            (let* ((sugg (unless (file-directory-p path)
                           (file-name-nondirectory path)))
                   (target (read-file-name "Save file as: " startdir nil nil sugg)))
              (momo/portal--emit out (list (expand-file-name target))))
          (momo/portal--pick-dired startdir multiple directory out))
      ;; C-g anywhere (including the save minibuffer or a stranded buffer) is a
      ;; clean cancel; `momo/portal--pick-dired' has already torn itself down.
      (quit (momo/portal--emit out nil))))
  ;; Return value is ignored by the wrapper; keep it small on the wire.
  t)

(provide 'dired-file-picker)
;;; dired-file-picker.el ends here
