;;; doom-modeline.el --- Doom modeline configuration -*- lexical-binding: t; -*-

;;; Commentary:
;; Configuration for the Doom modeline - a modern and minimal modeline.

;;; Code:

(use-package doom-modeline
  :ensure (:wait t)
  :custom
  ;; The time segment normally only renders in whichever window last had
  ;; focus (`doom-modeline--active'), which is nearly useless across many
  ;; EXWM frames on separate monitors -- exempt it so the clock is always
  ;; visible, like a real desktop panel clock.
  (doom-modeline-always-visible-segments '(time))
  :init
  (doom-modeline-mode 1)
  ;; Drop the 1-minute load-average figure display-time-mode appends after
  ;; the clock (e.g. the "1.77" in "11:08AM 1.77") -- just the time is wanted.
  (setq display-time-default-load-average nil)
  ;; A pared-down layout for EXWM (X11 client) buffers: these have no real
  ;; text (buffer-size is always 0), no file, no VCS/flycheck/lsp state, and
  ;; no debug-on-error relevance, so `buffer-position', `buffer-encoding',
  ;; `debug', `vcs', `check', etc. are all just noise. `misc-info' stays so
  ;; global-mode-string content (e.g. a future EXWM workspace indicator)
  ;; still renders here. See `momo/exwm-modeline-setup' in system/exwm.el.
  (doom-modeline-def-modeline 'exwm
    '(bar window-number buffer-info)
    '(misc-info major-mode time)))

(provide 'doom-modeline)
;;; doom-modeline.el ends here
