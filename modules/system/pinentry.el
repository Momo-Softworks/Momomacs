;;; pinentry.el --- Emacs pinentry integration -*- lexical-binding: t; -*-

;;; Commentary:
;; Route GnuPG pinentry prompts into Emacs when gpg-agent allows it.

;;; Code:

(use-package pinentry
  :init
  ;; Prompt for GnuPG passphrases in the Emacs minibuffer (loopback) instead
  ;; of a graphical dialog, for EPG-mediated operations (opening encrypted
  ;; files, signing, etc.).  Requires `allow-loopback-pinentry' in
  ;; gpg-agent.conf.  Direct gpg subprocesses (e.g. `pass show' driven by
  ;; mbsync) still go through gpg-agent's configured pinentry-program; in
  ;; practice the agent is already unlocked by the first EPG op, so those
  ;; reuse the cached passphrase rather than prompting.
  (setq epg-pinentry-mode 'loopback)
  :config
  (pinentry-start))

(provide 'pinentry)
;;; pinentry.el ends here
