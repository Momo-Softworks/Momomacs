;;; exwm.el --- EXWM configuration -*- lexical-binding: t; -*-

;;; Commentary:
;; EXWM configuration following the upstream wiki structure while keeping the
;; surrounding Momomacs module layout intact.

;;; Code:

(defvar exwm-systemtray-height)
(defvar exwm-randr-workspace-monitor-plist)

(declare-function exwm-input-send-next-key "ext:exwm-input")
(declare-function exwm-workspace-rename-buffer "ext:exwm-workspace")
(declare-function exwm-wm-mode "ext:exwm")
(declare-function xdg-launcher-run-app "ext:xdg-launcher")
(declare-function momo/screensaver-lock "screensaver")

(defun momo/exwm-launch-command (command)
  "Launch shell COMMAND asynchronously."
  (start-process-shell-command command nil command))

(defun momo/exwm-shell-command (command)
  "Prompt for a shell COMMAND and launch it asynchronously."
  (interactive (list (read-shell-command "$ ")))
  (momo/exwm-launch-command command))

(defun momo/exwm-open-terminal ()
  "Open an `eat' terminal buffer."
  (interactive)
  (require 'eat)
  (eat))

(defun momo/exwm-modeline-setup ()
  "Switch an EXWM buffer to the pared-down `exwm' modeline layout.
See the `doom-modeline-def-modeline' call in UI/doom-modeline.el for
which segments that layout keeps. Two icons are disabled separately
here rather than dropped from the layout, since both belong to the
`buffer-info'/`major-mode' segments whose text is still wanted:
- `doom-modeline-major-mode-icon' would render as the Xorg logo
  (nf-linux-xorg) -- clutter, not information.
- `doom-modeline-buffer-state-icon' is a read-only padlock, but EXWM
  buffers are always read-only (they are a handle onto an X window,
  not editable text), so it never changes and never says anything."
  (setq-local doom-modeline-major-mode-icon nil
              doom-modeline-buffer-state-icon nil)
  (doom-modeline-set-modeline 'exwm))

(defun momo/exwm-rename-buffer-by-class ()
  "Rename an EXWM buffer to its X class name."
  (when (and (boundp 'exwm-class-name) exwm-class-name)
    (exwm-workspace-rename-buffer exwm-class-name)))

(defun momo/exwm-rename-buffer-by-title ()
  "Rename select EXWM buffers using their window title."
  (when (and (boundp 'exwm-class-name)
             (boundp 'exwm-title)
             exwm-class-name
             exwm-title
             (member exwm-class-name '("Firefox" "LibreWolf" "Chromium")))
    (exwm-workspace-rename-buffer exwm-title)))

(defun momo/exwm-screenshot (&optional full to-file)
  "Capture a screenshot of an interactively-selected region.
With FULL non-nil, capture the whole screen instead.

By default the image is copied to the clipboard and no file is
written.  When TO-FILE is non-nil (interactively, with a prefix
argument) the image is instead saved into
`momo-exwm-screenshot-directory' under a timestamped name, and once
written its path is copied to the kill ring."
  (interactive (list nil current-prefix-arg))
  (if to-file
      (let* ((dir (expand-file-name momo-exwm-screenshot-directory))
             (file (expand-file-name
                    (format-time-string "screenshot-%Y-%m-%d-%H%M%S.png")
                    dir))
             (template (if full
                           momo-exwm-screenshot-full-command
                         momo-exwm-screenshot-region-command))
             (program (car (split-string template "[ \t]+" t))))
        (unless (and program (executable-find program))
          (user-error "Screenshot command %S not found on PATH" program))
        (make-directory dir t)
        (make-process
         :name "exwm-screenshot"
         :command (list shell-file-name shell-command-switch
                        (replace-regexp-in-string
                         "%f" (shell-quote-argument file) template t t))
         :sentinel (lambda (_proc event)
                     (when (and (string-prefix-p "finished" event)
                                (file-exists-p file))
                       (kill-new file)
                       (message "Screenshot saved: %s (path copied)" file)))))
    (let* ((template (if full
                         momo-exwm-screenshot-full-clip-command
                       momo-exwm-screenshot-region-clip-command))
           (program (car (split-string template "[ \t]+" t))))
      (unless (and program (executable-find program))
        (user-error "Screenshot command %S not found on PATH" program))
      (make-process
       :name "exwm-screenshot"
       :command (list shell-file-name shell-command-switch template)
       :sentinel (lambda (_proc event)
                   (when (string-prefix-p "finished" event)
                     (message "Screenshot copied to clipboard")))))))

(defun momo/exwm-screenshot-annotate (&optional to-file)
  "Capture a region, draw on it, then place the annotated image on the
clipboard.  With a prefix argument TO-FILE, save it into
`momo-exwm-screenshot-directory' under a timestamped name instead, and
copy that path to the kill ring."
  (interactive "P")
  (let* ((file (and to-file
                    (expand-file-name
                     (format-time-string "screenshot-%Y-%m-%d-%H%M%S.png")
                     (expand-file-name momo-exwm-screenshot-directory))))
         (template (if to-file
                       momo-exwm-screenshot-annotate-command
                     momo-exwm-screenshot-annotate-clip-command))
         (program (car (split-string template "[ \t]+" t))))
    (unless (and program (executable-find program))
      (user-error "Screenshot command %S not found on PATH" program))
    (when to-file
      (make-directory (file-name-directory file) t))
    (make-process
     :name "exwm-screenshot"
     :command (list shell-file-name shell-command-switch
                    (if to-file
                        (replace-regexp-in-string
                         "%f" (shell-quote-argument file) template t t)
                      template))
     :sentinel (lambda (_proc event)
                 (when (string-prefix-p "finished" event)
                   (if (and file (file-exists-p file))
                       (progn (kill-new file)
                              (message "Screenshot saved: %s (path copied)" file))
                     (message "Annotated screenshot copied to clipboard")))))))

(defun momo/exwm-run-init-commands ()
  "Run commands listed in `momo-exwm-init-commands'.
A command that is a plain invocation is skipped when its program is not
installed, so a stale entry degrades quietly instead of erroring at
login.  That guard cannot be applied to a command containing shell
syntax -- a variable assignment, pipeline or conditional -- because its
first word is not a program name at all: an entry beginning
\"ext=$(xrandr ...\" was being dropped silently, which is precisely the
failure the guard is supposed to make survivable, not cause.  Such
commands go to the shell, the only thing that can parse them."
  (dolist (command momo-exwm-init-commands)
    (let ((program (car (split-string command "[ \t]+" t))))
      (when (or (string-match-p "[=$|;&<>(){}`]" command)
                (and program (executable-find program)))
        (momo/exwm-launch-command command)))))

(use-package desktop-environment
  :demand t
  :custom
  (desktop-environment-music-toggle-command
   "playerctl --player=spotify,%any play-pause")
  (desktop-environment-music-next-command
   "playerctl --player=spotify,%any next")
  (desktop-environment-music-previous-command
   "playerctl --player=spotify,%any previous")
  (desktop-environment-music-stop-command
   "playerctl --player=spotify,%any stop")
  (desktop-environment-volume-get-command
   "pactl get-sink-volume @DEFAULT_SINK@")
  (desktop-environment-volume-set-command
   "pactl set-sink-volume @DEFAULT_SINK@ %s")
  (desktop-environment-volume-normal-increment "+5%")
  (desktop-environment-volume-normal-decrement "-5%")
  (desktop-environment-volume-small-increment "+1%")
  (desktop-environment-volume-small-decrement "-1%")
  (desktop-environment-volume-toggle-command
   "pactl set-sink-mute @DEFAULT_SINK@ toggle")
  (desktop-environment-volume-toggle-microphone-command
   "pactl set-source-mute @DEFAULT_SOURCE@ toggle")
  (desktop-environment-volume-toggle-regexp nil))

(use-package exwm
  :demand t
  :config
  (require 'exwm-randr)
  (require 'exwm-systemtray)

  (setq exwm-workspace-number momo-exwm-workspace-number
        exwm-workspace-warp-cursor t
        exwm-layout-show-all-buffers t
        exwm-workspace-show-all-buffers t
        exwm-systemtray-height 24
        mouse-autoselect-window nil
        focus-follows-mouse nil
        exwm-input-prefix-keys
        '(?\t ?\C-x ?\C-u ?\C-h ?\M-x ?\M-& ?\M-: ?\C-\M-j ?\C-\\)
        exwm-input-simulation-keys
        '(([?\C-b] . [left])
          ([?\C-f] . [right])
          ([?\C-p] . [up])
          ([?\C-n] . [down])
          ([?\C-a] . [home])
          ([?\C-e] . [end])
          ([?\M-v] . [prior])
          ([?\C-v] . [next])
          ([?\C-d] . [delete])
          ([?\C-k] . [S-end delete])))

  (setq exwm-input-global-keys
        `(([?\s-r] . exwm-reset)
          ([?\s-w] . exwm-workspace-switch)
          ([?\s-&] . momo/exwm-shell-command)
          (,(kbd "<XF86AudioPlay>") . desktop-environment-toggle-music)
          (,(kbd "<XF86AudioPause>") . desktop-environment-toggle-music)
          (,(kbd "<XF86AudioNext>") . desktop-environment-music-next)
          (,(kbd "<XF86AudioPrev>") . desktop-environment-music-previous)
          (,(kbd "<XF86AudioStop>") . desktop-environment-music-stop)
          (,(kbd "<XF86AudioRaiseVolume>") . desktop-environment-volume-increment)
          (,(kbd "<XF86AudioLowerVolume>") . desktop-environment-volume-decrement)
          (,(kbd "<XF86AudioMute>") . desktop-environment-toggle-mute)
          (,(kbd "<XF86AudioMicMute>") . desktop-environment-toggle-microphone-mute)
          (,(kbd "<XF86MonBrightnessUp>") . desktop-environment-brightness-increment)
          (,(kbd "<XF86MonBrightnessDown>") . desktop-environment-brightness-decrement)
          ;; Manual lock.  The same entry point the idle timer in
          ;; system/screensaver.el uses, so pressing it twice or racing the
          ;; timer cannot stack two lockers.
          (,(kbd "s-l") . momo/screensaver-lock)
          (,(kbd "s-p") . xdg-launcher-run-app)
          (,(kbd "s-`") . (lambda ()
                            (interactive)
                            (exwm-workspace-switch-create 0)))
          (,(kbd "s-<return>") . momo/exwm-open-terminal)
          (,(kbd "s-b") . (lambda ()
                             (interactive)
                             (momo/exwm-launch-command momo-exwm-default-browser-command)))
          (,(kbd "s-g") . exwm-input-grab-keyboard)
          (,(kbd "s-s") . momo/exwm-screenshot)
          (,(kbd "s-S") . (lambda ()
                            (interactive)
                            (momo/exwm-screenshot t current-prefix-arg)))
          (,(kbd "<print>") . momo/exwm-screenshot)
          (,(kbd "s-a") . momo/exwm-screenshot-annotate)
          ,@(mapcar (lambda (i)
                      `(,(kbd (format "s-%d" i)) .
                        (lambda ()
                          (interactive)
                          (exwm-workspace-switch-create ,i))))
                    (number-sequence 0 9))))

  (add-hook 'exwm-mode-hook #'momo/exwm-modeline-setup)
  (add-hook 'exwm-update-class-hook #'momo/exwm-rename-buffer-by-class)
  (add-hook 'exwm-update-title-hook #'momo/exwm-rename-buffer-by-title)
  (add-hook 'exwm-init-hook #'momo/exwm-run-init-commands)
  (add-hook 'exwm-floating-setup-hook
            (lambda ()
              (setq-local mode-line-format nil)))

  (define-key exwm-mode-map [?\t] #'self-insert-command)
  (define-key exwm-mode-map [?\n] #'self-insert-command)
  (define-key exwm-mode-map (kbd "C-q") #'exwm-input-send-next-key)

  (setq exwm-randr-workspace-monitor-plist
        momo-exwm-randr-workspace-monitor-plist)

  (add-hook 'exwm-randr-screen-change-hook
            (lambda ()
              (when (executable-find "xrandr")
                (start-process-shell-command "xrandr" nil momo-exwm-xrandr-command))))

  (display-time-mode 1)
  (exwm-systemtray-mode 1)
  (exwm-randr-mode 1)
  (exwm-wm-mode 1))

(provide 'exwm)
;;; exwm.el ends here
