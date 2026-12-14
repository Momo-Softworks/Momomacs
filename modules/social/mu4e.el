;;; mu4e.el --- Portable multi-account mail configuration -*- lexical-binding: t; -*-

;;; Commentary:
;; Momomacs owns portable mu4e behavior while account identities remain in an
;; external XDG file.  Guix Home can generate that file declaratively; users on
;; other systems can create it themselves.  The file must set
;; `momo-mail-accounts' to a list of account plists documented in README.org.
;; Credentials never belong in that file.

;;; Code:

(require 'cl-lib)
(require 'subr-x)

(defgroup momo-mail nil
  "Multi-account email in Momomacs."
  :prefix "momo-mail-"
  :group 'momo)

(defcustom momo-mail-accounts-file
  (expand-file-name
   "momomacs/mail-accounts.el"
   (or (getenv "XDG_CONFIG_HOME")
       (expand-file-name ".config" (or (getenv "HOME") "~"))))
  "File that sets `momo-mail-accounts'.
The file contains public account metadata only.  Passwords, OAuth client
secrets, and tokens must be kept in a credential store outside this file."
  :type 'file
  :group 'momo-mail)

(defcustom momo-mail-maildir
  (expand-file-name "Mail" (or (getenv "HOME") "~"))
  "Root Maildir synchronized by mbsync and indexed by mu."
  :type 'directory
  :group 'momo-mail)

(defcustom momo-mail-update-interval 300
  "Seconds between automatic mbsync runs while mu4e is active."
  :type 'integer
  :group 'momo-mail)

(defvar momo-mail-accounts nil
  "Declarative mail account plists loaded from `momo-mail-accounts-file'.")

(defconst momo/mail-required-account-fields
  '(:name :address :full-name :maildir :sent :drafts :trash :archive)
  "Keys required in every entry of `momo-mail-accounts'.")

(defun momo/mail--duplicate-values (values)
  "Return duplicate strings from VALUES, preserving first duplicate order."
  (let (seen duplicates)
    (dolist (value values (nreverse duplicates))
      (if (member value seen)
          (unless (member value duplicates)
            (push value duplicates))
        (push value seen)))))

(defun momo/mail-validate-accounts (accounts)
  "Validate and return declarative mail ACCOUNTS.
Signal `user-error' for missing fields or ambiguous names and addresses."
  (unless (listp accounts)
    (user-error "momo-mail-accounts must be a list"))
  (dolist (account accounts)
    (unless (listp account)
      (user-error "Mail account must be a plist: %S" account))
    (dolist (field momo/mail-required-account-fields)
      (unless (and (plist-member account field)
                   (stringp (plist-get account field))
                   (not (string-empty-p (plist-get account field))))
        (user-error "Mail account %S needs a non-empty %S"
                    (or (plist-get account :name) account) field))))
  (dolist (field '(:name :address :maildir))
    (when-let* ((duplicates
                (momo/mail--duplicate-values
                 (mapcar (lambda (account) (plist-get account field)) accounts))))
      (user-error "Duplicate mail account %S values: %S" field duplicates)))
  accounts)

(defun momo/mail-load-accounts ()
  "Load and validate `momo-mail-accounts-file', when it exists."
  (setq momo-mail-accounts nil)
  (when (file-readable-p momo-mail-accounts-file)
    (load momo-mail-accounts-file nil 'nomessage)
    (momo/mail-validate-accounts momo-mail-accounts))
  momo-mail-accounts)

(defun momo/mail-account-matches-message-p (account message)
  "Return non-nil when MESSAGE belongs to ACCOUNT's Maildir root.
MESSAGE may be nil (e.g. when mu4e determines a context with no
message at point, such as in the main view); return nil in that case
rather than erroring."
  (when message
    (let* ((root (string-remove-suffix "/" (plist-get account :maildir)))
           (maildir (if (fboundp 'mu4e-message-field)
                        (mu4e-message-field message :maildir)
                      (plist-get message :maildir))))
      (and (stringp maildir)
           (or (string= maildir root)
               (string-prefix-p (concat root "/") maildir))))))

(defun momo/mail-context-vars (account)
  "Build mu4e context variables for ACCOUNT."
  `((user-mail-address . ,(plist-get account :address))
    (user-full-name . ,(plist-get account :full-name))
    (mu4e-sent-folder . ,(plist-get account :sent))
    (mu4e-drafts-folder . ,(plist-get account :drafts))
    (mu4e-trash-folder . ,(plist-get account :trash))
    (mu4e-refile-folder . ,(plist-get account :archive))
    (message-send-mail-function . message-send-mail-with-sendmail)
    (send-mail-function . sendmail-send-it)
    (sendmail-program . "msmtp")
    (message-sendmail-f-is-evil . t)
    (message-sendmail-envelope-from . header)
    (message-sendmail-extra-arguments
     . ("--read-envelope-from"
        ,(concat "--account=" (plist-get account :name))))))

(defun momo/mail-make-context (account)
  "Create a mu4e context from ACCOUNT."
  (make-mu4e-context
   :name (plist-get account :name)
   :match-func (lambda (message)
                 (momo/mail-account-matches-message-p account message))
   :vars (momo/mail-context-vars account)))

(defun momo/mail-configure-contexts ()
  "Install mu4e contexts from the validated declarative account list."
  (setq mu4e-contexts
        (mapcar #'momo/mail-make-context
                (momo/mail-validate-accounts momo-mail-accounts))))

(momo/mail-load-accounts)

(defun momo/mail-view-copy-url ()
  "Copy a URL from the current mu4e message, HTML or plain text.
mu4e only builds its numbered link map (which `mu4e-view-save-url' reads)
for plain-text renders; on HTML messages it defers to the shr renderer's
own links (see the `mu4e--view-html-displayed-p' guard in mu4e-view), so
that map stays nil and a bare `k' errors with \"hash-table-p, nil\".
Prefer the shr link at point, then mu4e's numbered picker, then
`shr-copy-url' as a fallback."
  (interactive)
  (let ((url (get-text-property (point) 'shr-url)))
    (cond
     ((stringp url)
      (kill-new url)
      (message "Copied URL: %s" url))
     ((and (boundp 'mu4e--view-link-map)
           (hash-table-p mu4e--view-link-map)
           (> (hash-table-count mu4e--view-link-map) 0))
      (call-interactively #'mu4e-view-save-url))
     (t
      (call-interactively #'shr-copy-url)))))

;; mu4e is distributed with the external `mu' program rather than ELPA, so
;; non-Guix users install it with their operating system package manager.
(use-package mu4e
  :ensure nil
  :commands (mu4e mu4e-compose-new)
  :bind (:map mu4e-view-mode-map
              ;; `k' (mu4e-view-save-url) errors on HTML-only messages; route it
              ;; through a copier that also handles shr links. See #2094.
              ("k" . momo/mail-view-copy-url))
  :init
  (setq mail-user-agent 'mu4e-user-agent
        mu4e-maildir momo-mail-maildir
        mu4e-get-mail-command "mbsync --all"
        mu4e-update-interval momo-mail-update-interval
        mu4e-change-filenames-when-moving t
        mu4e-compose-context-policy 'ask-if-none
        mu4e-context-policy 'pick-first
        message-kill-buffer-on-exit t)
  :config
  (momo/mail-load-accounts)
  (momo/mail-configure-contexts)
  ;; mu4e's favorite-bookmark modeline item (the "U:620/620" global segment)
  ;; defaults to a blunt ASCII "U:"/"N:"/"R:"/"C:" prefix. Every other icon in
  ;; this modeline (padlock, EXWM/Xorg glyph) comes from `nerd-icons', so swap
  ;; in matching mail glyphs here too instead of mu4e's plain-Unicode emoji
  ;; fallback, and turn on `mu4e-use-fancy-chars' so they're actually used.
  ;;
  ;; `nerd-icons-mdicon' (Material Design set) was tried first, but its
  ;; codepoints sit above the Basic Multilingual Plane (e.g. nf-md-email is
  ;; #xF01EE); an inactive mode-line's face fails to resolve a font for that
  ;; range and falls back to literal hex text. `nerd-icons-faicon' (Font
  ;; Awesome) codepoints stay in the ordinary #xE000-#xF8FF PUA -- the same
  ;; range the existing padlock/Xorg glyphs use, which render fine everywhere
  ;; -- so use that set instead. A trailing space is baked into each glyph
  ;; string (rather than patching mu4e's own formatting function) to put
  ;; daylight between the icon and the unread/total count that follows it.
  (setq mu4e-use-fancy-chars t
        mu4e-modeline-all-clear
        (cons "C:" (concat (nerd-icons-faicon "nf-fa-envelope_o") " "))
        mu4e-modeline-all-read
        (cons "R:" (concat (nerd-icons-faicon "nf-fa-envelope_open_o") " "))
        mu4e-modeline-unread-items
        (cons "U:" (concat (nerd-icons-faicon "nf-fa-envelope") " "))
        mu4e-modeline-new-items
        (cons "N:" (concat (nerd-icons-faicon "nf-fa-bell") " "))))

(provide 'momo-mu4e)
;;; mu4e.el ends here
