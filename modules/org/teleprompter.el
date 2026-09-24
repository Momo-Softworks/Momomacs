;;; teleprompter.el --- Top-pinned, large-font notes frame for recording -*- lexical-binding: t; -*-

;;; Commentary:
;; A small distraction-free frame pinned to the top of the screen, meant to
;; sit directly behind/under a monitor-top webcam. Reading from here keeps
;; your eyeline as close to the lens as the physical setup allows, instead
;; of looking down/sideways at a normal buffer in the middle of the screen.
;; Built entirely on core Emacs + Org + `view-mode' -- no new dependency.

;;; Code:

(require 'view)

(defcustom momo-teleprompter-height-lines 8
  "Height, in text lines, of the teleprompter frame."
  :type 'integer
  :group 'momo)

(defcustom momo-teleprompter-width-fraction 0.35
  "Width of the teleprompter frame, as a fraction of its target monitor's
pixel width (the monitor under the selected frame when the command is
invoked -- not the combined width of a multi-monitor setup)."
  :type 'float
  :group 'momo)

(defcustom momo-teleprompter-font-height 240
  "Font height (1/10 pt, as `set-face-attribute's :height expects) used in the
teleprompter frame -- large enough to read without leaning toward the screen."
  :type 'integer
  :group 'momo)

(defvar momo-teleprompter--frame nil
  "The live teleprompter frame, or nil if none is open.")

(defvar momo-teleprompter--last-file nil
  "Last file opened in the teleprompter, offered as the default next time.")

(defun momo/teleprompter-quit ()
  "Close the teleprompter frame."
  (interactive)
  (when (frame-live-p momo-teleprompter--frame)
    (delete-frame momo-teleprompter--frame))
  (setq momo-teleprompter--frame nil))

(defun momo/teleprompter (file)
  "Open FILE in a small, top-pinned, large-font teleprompter frame.

The frame is undecorated, mode-line-free, and horizontally centered at
the very top of the display. `\\[View-scroll-page-forward]' (SPC) pages
forward, `\\[View-scroll-page-backward]' (DEL) pages back, and `q' closes
the frame -- all standard `view-mode' bindings."
  (interactive
   (list (read-file-name "Teleprompter file: " nil
                          momo-teleprompter--last-file t
                          (file-name-nondirectory (or momo-teleprompter--last-file "")))))
  (setq momo-teleprompter--last-file file)
  (momo/teleprompter-quit)
  ;; Captured before `make-frame' below, which would otherwise become the
  ;; selected frame and make this look at itself instead of your actual
  ;; monitor.  On a multi-monitor setup, this is what keeps the teleprompter
  ;; confined to (and centered on) the one monitor you're actually working
  ;; from -- e.g. the one the webcam sits on top of -- instead of centering
  ;; across the combined virtual desktop and straddling the gap between
  ;; monitors.
  (let* ((monitor-geometry (alist-get 'geometry (frame-monitor-attributes)))
         (monitor-x (nth 0 monitor-geometry))
         (monitor-y (nth 1 monitor-geometry))
         (monitor-width (nth 2 monitor-geometry))
         (buf (find-file-noselect file))
         (frame (make-frame
                 `((name . "teleprompter")
                   (minibuffer . nil)
                   (menu-bar-lines . 0)
                   (tool-bar-lines . 0)
                   (vertical-scroll-bars . nil)
                   (left-fringe . 0)
                   (right-fringe . 0)
                   (undecorated . t)
                   ;; EXWM turns every new graphical frame into a full
                   ;; workspace -- pinned fullscreen to a monitor via
                   ;; exwm-randr -- unless it carries `unsplittable', which
                   ;; `exwm-workspace--on-after-make-frame' explicitly
                   ;; recognizes as "this is a floating frame, leave its
                   ;; geometry alone."  Without this, `set-frame-position'/
                   ;; `set-frame-size' below get silently overridden back to
                   ;; whatever monitor EXWM assigns the frame to.
                   (unsplittable . t)
                   (left . 0)
                   (top . 0)))))
    (setq momo-teleprompter--frame frame)
    ;; Set the frame's own default font size (not a per-buffer face remap)
    ;; so its character grid -- what `width'/`height' below and
    ;; `frame-char-width' actually measure -- matches the large font,
    ;; rather than staying keyed to Emacs's normal small default font.
    (set-face-attribute 'default frame :height momo-teleprompter-font-height)
    (let* ((target-width-px (round (* monitor-width momo-teleprompter-width-fraction)))
           (width-cols (max 20 (round (/ target-width-px (float (frame-char-width frame)))))))
      (set-frame-size frame width-cols momo-teleprompter-height-lines))
    (set-window-buffer (frame-first-window frame) buf)
    ;; Center horizontally within the target monitor now that the frame's
    ;; real pixel width -- based on the just-applied large-font character
    ;; grid -- is known.
    (set-frame-position frame
                         (max monitor-x
                              (round (+ monitor-x (/ (- monitor-width (frame-pixel-width frame)) 2))))
                         monitor-y)
    (select-frame-set-input-focus frame)
    (with-current-buffer buf
      (setq-local mode-line-format nil)
      (setq-local header-line-format nil)
      (visual-line-mode 1)
      (when (derived-mode-p 'org-mode)
        (org-fold-show-all))
      (goto-char (point-min))
      (setq-local View-exit-action (lambda (_buf) (momo/teleprompter-quit)))
      (view-mode 1))))

(global-set-key (kbd "C-c t") #'momo/teleprompter)

(provide 'teleprompter)
;;; teleprompter.el ends here
