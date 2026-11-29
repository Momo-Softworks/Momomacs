;;; emcp.el --- Let Claude and other MCP clients work in this Emacs -*- lexical-binding: t; -*-

;;; Commentary:
;; Installs emcp (https://github.com/chubbymomo/emcp.el), which gives MCP
;; clients such as Claude structured tools for Org TODOs and the agenda,
;; capture (with the templates in config/org-config.el), org-roam notes,
;; files, an undo history and Syncthing status.  A small bridge in the emcp
;; repository connects a client to this Emacs's server socket.
;;
;; Nothing happens unless `momo-emcp-enable' is t, so set that in your
;; personal early.el on the machines where you want it.  The tools can only
;; touch these directories (emcp's "roots"):
;;
;;   org     `momo-capture-directory'
;;   roam    `momo-roam-directory'
;;   config  `momo-personal-dir', when it exists
;;   emacs   `user-emacs-directory', only with `momo-emcp-include-config'
;;
;; NB: like packwiz.el, this file does NOT `(provide 'emcp)'; the package
;; itself provides that feature.

;;; Code:

(defun momo/emcp-roots ()
  "The directories emcp may work in, from the Momomacs path settings."
  (append
   `(("org" . ,momo-capture-directory)
     ("roam" . ,momo-roam-directory))
   (when (file-directory-p momo-personal-dir)
     `(("config" . ,momo-personal-dir)))
   (when momo-emcp-include-config
     `(("emacs" . ,user-emacs-directory)))))

(when momo-emcp-enable
  (use-package emcp
    :ensure (emcp :host github :repo "chubbymomo/emcp.el")
    :demand t
    :init
    (unless (bound-and-true-p emcp-roots)
      (setq emcp-roots (momo/emcp-roots)))
    :config
    (emcp-mode 1)))

;;; emcp.el ends here
