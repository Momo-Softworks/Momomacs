;;; citeproc.el --- Citation processing configuration -*- lexical-binding: t; -*-

;; Citeproc is disabled for now. It previously forced every LaTeX export's
;; `org-cite-export-processors' to `biblatex', which makes Org unconditionally
;; insert `\usepackage{biblatex}' into the preamble of every exported
;; document -- even ones with zero citations -- via
;; `org-cite-biblatex-prepare-preamble' running as that processor's
;; `:export-finalizer' regardless of whether any citation is actually
;; present. That broke plain, citation-free PDF exports (e.g.
;; Self/school/ids2935/presentation.org) with "File `biblatex.sty' not
;; found" once biblatex wasn't installed, and would keep requiring it be
;; installed for documents that never cite anything. Leaving Org's own
;; default (no override) means a document only pulls in citation-processor
;; support when it actually uses citations.

(provide 'citeproc)
;;; citeproc.el ends here
