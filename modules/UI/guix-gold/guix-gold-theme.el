;;; guix-gold-theme.el --- Warm gold-and-ember theme for Scheme (dark)  -*- lexical-binding: t; -*-

;;; Commentary:

;; Gold keywords; ember builtins; periwinkle types/functions/numbers; pink
;; quotes/constants; green strings; rose errors.  Generated semantic text
;; tokens maintain >=7:1 across every declared dark surface.
;; Face set lives in guix-gold-palette.el; this file supplies the dark palette.
;;
;; Locked syntax decisions: function-name=periwinkle (params stay default fg),
;; variable-name=fg, constant=pink, doc=green italic, warning=ember.

;;; Code:

;; Find the shared palette on `load-path'.  Its dir is added by the framework
;; module and by Guix (guix-emacs); this fallback covers a bare direct load
;; (default-directory is always bound, so it also works at byte-compile time
;; when load-file-name/buffer-file-name are nil).
(eval-and-compile
  (add-to-list 'load-path
               (file-name-directory
                (or load-file-name buffer-file-name default-directory))))
(require 'guix-gold-colors)
(require 'guix-gold-palette)

(deftheme guix-gold
  "Warm gold-and-ember theme tuned for Scheme / Guix hacking (dark).")

(apply #'custom-theme-set-faces 'guix-gold
       (guix-gold--faces
        ;; The Guile generator emits an alist for stable, readable snapshots;
        ;; the shared face generator consumes a plist.
        (apply #'append
               (mapcar (lambda (entry)
                         (list (car entry) (cdr entry)))
                       guix-gold-generated-dark-colors))))

(custom-theme-set-variables
 'guix-gold
 '(rainbow-delimiters-max-face-count 4))

;;;###autoload
(when (and (boundp 'custom-theme-load-path) load-file-name)
  (add-to-list 'custom-theme-load-path
               (file-name-as-directory (file-name-directory load-file-name))))

(provide-theme 'guix-gold)
(provide 'guix-gold-theme)
;;; guix-gold-theme.el ends here
