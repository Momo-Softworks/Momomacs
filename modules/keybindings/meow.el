;; -*- lexical-binding: t; -*-
(defvar momo/meow-mu4e-state-keymap
  (let ((keymap (make-sparse-keymap)))
    (define-key keymap (kbd "SPC") 'meow-keypad)
    (define-key keymap [escape] 'ignore)
    keymap)
  "Meow keymap for mu4e's own read-only buffers (main/headers/view).

mu4e's main, headers, and view buffers all derive from modes that
would normally default to Meow's `motion' state, but Meow's motion
state overrides \"j\" and \"k\" globally (see `meow-motion-overwrite-define-key'
below).  mu4e uses both letters itself -- \"j\" jumps to a maildir/search
bookmark and \"k\" saves a URL in the message view -- alongside a long
list of other single-letter mark/action commands (\"d\", \"m\", \"r\", \"u\",
\"x\", ...).  A dedicated state that claims only SPC (the Meow leader)
and escape leaves every one of mu4e's native bindings untouched.")

(meow-define-state mu4e
  "Meow state for mu4e's own read-only buffers.
Keeps mu4e's native single-letter bindings (j/k/n/p/d/m/r/u/x/...)
completely intact while still exposing the Meow leader via SPC."
  :lighter " [mu4e]"
  :keymap momo/meow-mu4e-state-keymap)

(defun momo/meow-compat-setup ()
  "Configure mode-specific defaults for Meow.

The policy is:
- editing buffers start modal (`normal')
- external app/chat/terminal input starts pass-through-ish (`insert')
- read-only UI buffers start navigational (`motion')
- Dired keeps ranger-style local h/l navigation, so it starts in `motion'.
- mu4e's own read-only buffers start in the dedicated `mu4e' state (see
  `momo/meow-mu4e-state-keymap') instead of `motion', since mu4e's
  single-letter bindings would otherwise collide with Meow's global
  motion-state overrides of \"j\" and \"k\"."
  (dolist (entry '((conf-mode . normal)
                   (prog-mode . normal)
                   (text-mode . normal)
                   (fundamental-mode . normal)
                   (minibuffer-mode . insert)
                   (eca-chat-mode . insert)
                   (eat-mode . insert)
                   (dashboard-mode . motion)
                   (dired-mode . motion)
                   (dirvish-directory-view-mode . motion)
                   (eww-mode . motion)
                   (help-mode . motion)
                   (messages-buffer-mode . motion)
                   (special-mode . motion)
                   (mu4e-main-mode . mu4e)
                   (mu4e-headers-mode . mu4e)
                   (mu4e-view-mode . mu4e)))
    (setf (alist-get (car entry) meow-mode-state-list) (cdr entry))))

(defun meow-setup ()
  (setq meow-cheatsheet-layout meow-cheatsheet-layout-qwerty)
  (momo/meow-compat-setup)
  (meow-motion-overwrite-define-key
   '("j" . meow-next)
   '("k" . meow-prev)
   '("<escape>" . ignore))
  (meow-leader-define-key
   ;; SPC j/k will run the original command in MOTION state.
   '("j" . "H-j")
   '("k" . "H-k")
   ;; Use SPC (0-9) for digit arguments.
   '("1" . meow-digit-argument)
   '("2" . meow-digit-argument)
   '("3" . meow-digit-argument)
   '("4" . meow-digit-argument)
   '("5" . meow-digit-argument)
   '("6" . meow-digit-argument)
   '("7" . meow-digit-argument)
   '("8" . meow-digit-argument)
   '("9" . meow-digit-argument)
   '("0" . meow-digit-argument)
   '("/" . meow-keypad-describe-key)
   '("?" . meow-cheatsheet)
   ;; Ergonomic aliases.  The existing C-c leaders remain available as
   ;; fallbacks, and Meow's leader can still reach them as SPC m/o/n/c.
   '("b" . consult-buffer)
   '("m k" . packwiz-dispatch)
   '("o c" . org-capture)
   '("o r" . org-refile)
   '("n f" . org-roam-node-find)
   '("n c" . org-roam-capture)
   '("n i" . org-roam-node-insert)
   '("n j" . org-roam-dailies-capture-today)
   '("c r" . momo/reload-config)
   '("c o" . momo/open-config))
  (meow-normal-define-key
   '("0" . meow-expand-0)
   '("9" . meow-expand-9)
   '("8" . meow-expand-8)
   '("7" . meow-expand-7)
   '("6" . meow-expand-6)
   '("5" . meow-expand-5)
   '("4" . meow-expand-4)
   '("3" . meow-expand-3)
   '("2" . meow-expand-2)
   '("1" . meow-expand-1)
   '("-" . negative-argument)
   '(";" . meow-reverse)
   '("," . meow-inner-of-thing)
   '("." . meow-bounds-of-thing)
   '("[" . meow-beginning-of-thing)
   '("]" . meow-end-of-thing)
   '("a" . meow-append)
   '("A" . meow-open-below)
   '("b" . meow-back-word)
   '("B" . meow-back-symbol)
   '("c" . meow-change)
   '("d" . meow-delete)
   '("D" . meow-backward-delete)
   '("e" . meow-next-word)
   '("E" . meow-next-symbol)
   '("f" . meow-find)
   '("g" . meow-cancel-selection)
   '("G" . meow-grab)
   '("h" . meow-left)
   '("H" . meow-left-expand)
   '("i" . meow-insert)
   '("I" . meow-open-above)
   '("j" . meow-next)
   '("J" . meow-next-expand)
   '("k" . meow-prev)
   '("K" . meow-prev-expand)
   '("l" . meow-right)
   '("L" . meow-right-expand)
   '("m" . meow-join)
   '("n" . meow-search)
   '("o" . meow-block)
   '("O" . meow-to-block)
   '("p" . meow-yank)
   '("q" . meow-quit)
   '("Q" . meow-goto-line)
   '("r" . meow-replace)
   '("R" . meow-swap-grab)
   '("s" . meow-kill)
   '("t" . meow-till)
   '("u" . meow-undo)
   '("U" . meow-undo-in-selection)
   '("v" . meow-visit)
   '("w" . meow-mark-word)
   '("W" . meow-mark-symbol)
   '("x" . meow-line)
   '("X" . meow-goto-line)
   '("y" . meow-save)
   '("Y" . meow-sync-grab)
   '("z" . meow-pop-selection)
   '("'" . repeat)
   '("<escape>" . ignore)))

(defun momo/meow-disable-in-exwm ()
  "Turn Meow off entirely in `exwm-mode' buffers.
These buffers are always empty (they represent an X11 client, not
text), so there is never a reason to be in `meow-normal' on one --
`insert' state was the previous policy, but `meow-insert-state-keymap'
still binds <escape> to `meow-insert-exit', which swallows an Escape
keypress meant for the X client during `exwm-input-line-mode' (neither
`exwm-mode-map' nor the global map bind it, so nothing else would).
Disabling Meow here removes that shadowing and the per-keystroke
overhead of Meow's command hooks while typing into an app.

Appended (not prepended) to `after-change-major-mode-hook' so this
always runs after `meow-global-mode-enable-in-buffer', regardless of
which of meow.el/exwm.el happens to load first."
  (when (derived-mode-p 'exwm-mode)
    (meow-mode -1)))

(use-package meow
  :config
  (meow-setup)
  (meow-global-mode 1)
  (setq meow-use-clipboard 1)
  (add-hook 'after-change-major-mode-hook #'momo/meow-disable-in-exwm t))


