;; -*- lexical-binding: t; -*-
;;; parinfer-rust.el — Parinfer minor mode via parinfer-rust
;;;
;;; parinfer-rust-mode is a minor mode that automatically manages parentheses
;;; in Lisp code by inferring close-parens from indentation (indent/smart modes)
;;; or correcting indentation from parens (paren mode).  The actual computation
;;; is done by the parinfer-rust-emacs Rust shared library.
;;;
;;; When installed via Guix (momo-use-guix), the library path is patched at
;;; package build time to point at the Guix store; no manual configuration
;;; is needed.  When installed via Elpaca, the library auto-downloads.
;;;
;;; NOTE: The emacs Rust crate (v0.19.0) in parinfer-rust-emacs is
;;; incompatible with Emacs 30's module ABI.  Loading the .so via `load'
;;; / `require' (which parinfer-rust-mode.el does at top level) calls
;;; emacs_module_init which returns error 2: provide succeeds but function
;;; registration fails.  A subsequent `module-load' call on the same handle
;;; completes the registration.  We do this in :config so it runs after
;;; parinfer-rust-mode.el's top-level require has done the partial init.
;;; Once the emacs crate is updated for Emacs 30 this whole block goes away.

(use-package parinfer-rust-mode
  :commands (parinfer-rust-mode
             parinfer-rust-switch-mode
             parinfer-rust-toggle-disable
             parinfer-rust-toggle-paren-mode)
  :hook ((emacs-lisp-mode . parinfer-rust-mode)
         (lisp-mode . parinfer-rust-mode)
         (scheme-mode . parinfer-rust-mode)
         (racket-mode . parinfer-rust-mode))
  :init
  ;; Never auto-download — the Guix package provides the library, and on
  ;; non-Guix machines Elpaca + the default download works fine.
  (setq parinfer-rust-auto-download nil)
  ;; Skip the initial indentation check.  With the default 'defer setting,
  ;; parinfer can false-positive on unbalanced quotes inside comment blocks
  ;; and stall in a half-enabled state.  'nil means "just run, don't ask."
  (setq parinfer-rust-check-before-enable nil)
  ;; parinfer-rust-flycheck.el incorrectly declares this only inside
  ;; eval-when-compile; declare it here so flycheck doesn't error with
  ;; "void-variable" before parinfer first executes.
  (defvar parinfer-rust--error nil)
  :config
  ;; We use flycheck, not flymake.  parinfer-rust-flymake.el unconditionally
  ;; adds itself to parinfer-rust-mode-hook and errors when flymake isn't
  ;; initialized.  Remove it.
  (remove-hook 'parinfer-rust-mode-hook 'parinfer-rust-setup-flymake)
  ;; Auto-disable conflicting minor modes (smartparens, electric-pair, etc.)
  (setq parinfer-rust-disable-troublesome-modes t)
  (add-to-list 'parinfer-rust-troublesome-modes 'smartparens-mode)
  ;; Complete the module initialization (see NOTE at top of file).
  ;; parinfer-rust-mode.el's top-level `require' has already partially
  ;; loaded the .so (provide succeeded, function registration failed).
  ;; A second call via module-load finishes the job.
  (unless (fboundp 'parinfer-rust-version)
    (condition-case nil
        (module-load parinfer-rust-library)
      (error nil)))
  ;; org-babel-tangle builds each tangled file's output in an invisible
  ;; buffer via `find-file-noselect' -- real major-mode, real
  ;; buffer-file-name, but NEVER shown in any window, then written and
  ;; killed (see `org-babel-with-temp-filebuffer' in ob-tangle.el). That
  ;; still fires this file's mode `:hook's and turns parinfer-rust-mode
  ;; on in its normal "deferred" state (not just via the force-enable
  ;; advice below). Parinfer's async paren-inference then runs on
  ;; bulk-`insert'ed (not typed) text and can corrupt it before
  ;; `write-region' finishes: confirmed 2026-07-28 via a tangle to a
  ;; remote TRAMP target that silently reordered/dropped parentheses --
  ;; a fast local write finished before the async correction landed, a
  ;; slower network write didn't, which is why it looked TRAMP-specific
  ;; at first. Just guarding the force-enable advice below turned out
  ;; NOT to be enough (deferred activation alone still corrupted
  ;; things under test) -- the fix that actually held up is keeping
  ;; parinfer-rust-mode from turning on at all in tangle's own
  ;; buffers, by removing it from the relevant mode hooks for the
  ;; dynamic extent of the tangle.
  (defvar momo/org-babel-tangle-in-progress nil
    "Non-nil for the dynamic extent of `org-babel-tangle'.
Also used by the force-enable advice below as a defense-in-depth
guard, though the real fix is the hook removal here.")
  ;; The let* below must bind these hooks dynamically even when
  ;; scheme/racket haven't loaded yet (tangling is what loads them), so
  ;; declare them special under lexical-binding.
  (defvar scheme-mode-hook nil)
  (defvar racket-mode-hook nil)
  (with-eval-after-load 'ob-tangle
    (advice-add 'org-babel-tangle :around
                (lambda (orig-fn &rest args)
                  (let* ((momo/org-babel-tangle-in-progress t)
                         (scheme-mode-hook (remove 'parinfer-rust-mode scheme-mode-hook))
                         (lisp-mode-hook (remove 'parinfer-rust-mode lisp-mode-hook))
                         (emacs-lisp-mode-hook (remove 'parinfer-rust-mode emacs-lisp-mode-hook))
                         (racket-mode-hook (remove 'parinfer-rust-mode racket-mode-hook)))
                    (apply orig-fn args)))))
  ;; parinfer-rust-mode defers full activation when the buffer isn't in
  ;; the selected window (e.g. restored buffers at startup).  Force a
  ;; real enable whenever the mode turns on but the change tracker is
  ;; missing (the telltale sign of a deferred half-enable) -- except
  ;; during org-babel-tangle (see above), where forcing it corrupts the
  ;; buffer instead of fixing anything.
  (advice-add 'parinfer-rust-mode :after
              (lambda (&rest _)
                (when (and parinfer-rust-mode
                           (not parinfer-rust--change-tracker)
                           (not momo/org-babel-tangle-in-progress))
                  (parinfer-rust-mode-enable))))
  ;; A safe line-kill that won't fight parinfer's paren inference.
  (defun momo/parinfer-safe-kill-whole-line ()
    "Kill the current line with parinfer temporarily disabled."
    (interactive)
    (let ((was-disabled parinfer-rust--disable))
      (unless was-disabled (parinfer-rust-toggle-disable))
      (unwind-protect
          (kill-whole-line)
        (unless was-disabled (parinfer-rust-toggle-disable)))))
  :bind
  (:map parinfer-rust-mode-map
        ("C-c C-p t" . parinfer-rust-toggle-paren-mode)
        ("C-c C-p s" . parinfer-rust-switch-mode)
        ("C-c C-p d" . parinfer-rust-toggle-disable)
        ("<S-backspace>" . momo/parinfer-safe-kill-whole-line)))

(provide 'parinfer-rust)
;;; parinfer-rust.el ends here
