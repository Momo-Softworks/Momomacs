;;; org-config.el --- Org-mode capture and refile configuration -*- lexical-binding: t; -*-

;;; Commentary:
;; Configuration for org-mode, including capture templates, refile targets,
;; and general org-mode settings.

;;; Code:

;; General Org settings
(setq
 ;; Edit settings
 org-auto-align-tags nil
 org-tags-column 0
 org-catch-invisible-edits 'show-and-error
 org-special-ctrl-a/e t
 org-insert-heading-respect-content t

 ;; TODO dependencies -- a parent with :ORDERED: t blocks its children from
 ;; being marked DONE out of sequence; :NOBLOCKING: t exempts a specific
 ;; entry.  Off by default in Org; this system wants it on.
 org-enforce-todo-dependencies t

 ;; Clocking -- persist clock history across Emacs restarts (per the Org
 ;; manual's own recommended setup), so `C-c C-x C-i'/`C-c C-x C-o' (already
 ;; bound by Org itself in any org-mode buffer, no custom binding needed)
 ;; build a real record instead of losing history every session.
 org-clock-persist 'history

 ;; Effort estimates -- global discrete values + a COLUMNS format with a
 ;; clock-sum column, so `C-c C-x e' offers a fast-select list, column view
 ;; (`C-c C-x C-c') and the agenda's effort-based `/' filter work in any
 ;; file without a per-file #+PROPERTY/#+COLUMNS line.
 org-global-properties
 '(("Effort_ALL" . "0 0:10 0:30 1:00 2:00 3:00 4:00 5:00 6:00 7:00"))
 org-columns-default-format
 "%40ITEM(Task) %17Effort(Estimated Effort){:} %CLOCKSUM"

 ;; Fixed schedule blocks (workout, meals, appt-armed anchors) count against
 ;; the day's effort budget in agenda column view, since Samuel's schedule
 ;; is already appt.el-armed -- "how much room is actually left today"
 ;; accounts for what's already committed.
 org-agenda-columns-add-appointments-to-effort-sum t

 ;; Org styling, hide markup etc.
 org-hide-emphasis-markers t
 org-pretty-entities t
 org-ellipsis "…"
 org-startup-indented t

 ;; Agenda styling
 org-list-indent-offset 2
 org-indent-indentation-per-level 4
 org-agenda-tags-column 0
 org-agenda-block-separator ?─
 org-agenda-time-grid
 '((daily today require-timed)
   (800 1000 1200 1400 1600 1800 2000)
   " ┄┄┄┄┄ " "┄┄┄┄┄┄┄┄┄┄┄┄┄┄┄")
 org-agenda-current-time-string
 "◀── now ─────────────────────────────────────────────────")

;; Wires up the save/load hooks org-clock-persist needs (must be called,
;; not just set as a variable).
(org-clock-persistence-insinuate)

;; Set org directory
(setq org-directory momo-capture-directory)

;; Capture templates
;; "Todo" lands in the inbox, unprocessed -- clarifying/filing it into
;; tasks/projects/someday/waiting via `org-refile' is the weekly-review habit.
(setq org-capture-templates
      `(("t" "Todo" entry (file+headline ,(concat momo-capture-directory "/gtd/inbox.org") "Inbox")
         "* TODO %?\n  %i\n  %a")
        ("j" "Journal" entry (file+olp+datetree ,(concat momo-capture-directory "/gtd/journal.org"))
         "* %?\nEntered on %U\n  %i\n  %a")
	("i" "Idea" entry (file ,(concat momo-capture-directory "/gtd/ideas.org"))
         "* %?\n")
	("T" "Tickler" entry
         (file+headline ,(concat momo-capture-directory "/gtd/ticklers.org") "Tickler")
         "* %i%? \n %U")))

;; Refile configuration
(setq org-refile-allow-creating-parent-nodes 'confirm
      org-refile-use-outline-path 'file
      org-outline-path-complete-in-steps nil)

;; Refile targets -- where a processed inbox item actually goes to live
(setq org-refile-targets 
      `((,(expand-file-name "gtd/tasks.org" momo-capture-directory) :maxlevel . 9)
        (,(expand-file-name "gtd/someday.org" momo-capture-directory) :maxlevel . 9)
        (,(expand-file-name "gtd/projects.org" momo-capture-directory) :maxlevel . 9)
        (,(expand-file-name "gtd/waiting.org" momo-capture-directory) :maxlevel . 9)
        (,(expand-file-name "gtd/ticklers.org" momo-capture-directory) :maxlevel . 9)))

;; Centralize archiving instead of scattering a `foo_archive.org' next to
;; every source file.
(setq org-archive-location
      (concat (expand-file-name "gtd/archive/" momo-capture-directory) "%s_archive::"))

;; Single central attachment store, keyed by heading ID, instead of a
;; fragmented `data/' directory per source file.
(setq org-attach-directory (expand-file-name ".attach/" momo-capture-directory))

;; Domain tags -- subject lives in tags, not in forked directories, so the
;; GTD lists stay a single trusted pool.  Keys avoid `-' (not reliably a
;; valid tag character).
(setq org-tag-alist
      '(("momo_computing" . ?c)
        ("momo_softworks" . ?s)
        ("personal" . ?p)
        ("school" . ?o)
        ("church" . ?u)
        ("minecraft" . ?m)
        ("hobbies" . ?h)
        ("guix" . ?g)))

;; Agenda scope: every GTD list + every domain note file + any external
;; project files whitelisted via `momo-external-org-files', plus Samuel's
;; own schedule.  Deliberately excludes `gtd/archive/' (done/dead items)
;; and the twin's schedule (not Samuel's agenda to track).
(defun momo/org-agenda-file-list ()
  "Compute Org's full agenda/TODO scan list."
  (let ((skip-archive-p
         (lambda (dir)
           (not (string-equal (file-name-nondirectory (directory-file-name dir))
                               "archive")))))
    (append
     (directory-files-recursively
      (expand-file-name "gtd" momo-capture-directory) "\\.org$" nil skip-archive-p)
     (directory-files-recursively
      (expand-file-name "domains" momo-capture-directory) "\\.org$" nil skip-archive-p)
     (list (expand-file-name "schedule/samuel.org" momo-capture-directory))
     (seq-filter #'file-exists-p momo-external-org-files))))

(setq org-agenda-files (momo/org-agenda-file-list))

;; Agenda views: the default combined view, plus a filtered view per domain
;; tag so "just show me Momo Computing" (or Church, or Hobbies...) is one
;; keystroke away.
(setq org-agenda-custom-commands
      '(("n" "Agenda and all TODOs" ((agenda "") (alltodo "")))
        ("c" "Momo Computing" tags-todo "momo_computing")
        ("s" "Momo Softworks" tags-todo "momo_softworks")
        ("p" "Personal" tags-todo "personal")
        ("o" "School" tags-todo "school")
        ("u" "Church" tags-todo "church")
        ("m" "Minecraft" tags-todo "minecraft")
        ("h" "Hobbies" tags-todo "hobbies")
        ("g" "Guix" tags-todo "guix")))

;; Framework mechanisms -- structural defaults instead of rules to
;; remember, per PHILOSOPHY.org's "prefer framework enforcement over
;; convention for anything procedural."

(require 'org-id)

(defun momo/org-domain-tags ()
  "Current domain tags, as bare strings.
Derived from `org-tag-alist' rather than kept as a separate list, so
whatever counts as a domain tag for the agenda views is automatically
what counts here too -- one source of truth, nothing to keep in sync."
  (mapcar #'car org-tag-alist))

;; 1. Refile-time domain-tag enforcement -- `org-after-refile-insert-hook'
;; runs with point on the entry at its *new* location, right after
;; `org-refile' finishes.  This is the structural fix for the tagging gap
;; PHILOSOPHY.org names: nothing else forces the tag at the moment it
;; matters, so this hook does.
(defun momo/org-refile-check-domain-tag ()
  "Prompt for a domain tag if the just-refiled entry doesn't have one."
  (let ((tags (org-get-tags nil nil)))
    (unless (seq-some (lambda (tag) (member tag (momo/org-domain-tags))) tags)
      (if (y-or-n-p "No domain tag on this entry -- set one now? ")
          (org-set-tags-command)
        (message "Refiled without a domain tag -- invisible to every domain-filtered agenda view until tagged.")))))

(add-hook 'org-after-refile-insert-hook #'momo/org-refile-check-domain-tag)

;; 2. New project -- gtd/projects.org is the *sole* place a project's
;; actionable status lives.  domains/ is reference-only (catalog/context),
;; cross-referenced by tag, never a mirrored status entry -- see
;; PHILOSOPHY.org's Gaps section for why an earlier version of this
;; command wrote a duplicate entry into domains/ and why that was wrong.
(defun momo/org-new-project (name domain)
  "Create project NAME as a single gtd/projects.org heading tagged DOMAIN.
Does not touch domains/ -- if there's reference material for this
project, write it there yourself, deliberately, as its own action.
gtd/projects.org tagged by domain is the only place status lives."
  (interactive
   (list (read-string "Project name: ")
         (completing-read "Domain: " (momo/org-domain-tags) nil t)))
  (let ((gtd-file (expand-file-name "gtd/projects.org" momo-capture-directory))
        gtd-id)
    (with-current-buffer (find-file-noselect gtd-file)
      (goto-char (point-max))
      (unless (or (bobp) (bolp)) (insert "\n"))
      (insert (format "* TODO %s   :%s:\n" name domain))
      (forward-line -1)
      (setq gtd-id (org-id-get-create))
      (save-buffer))
    (message "Created %S in gtd/projects.org, tagged %s (id:%s)." name domain gtd-id)))

;; 3. Weekly review -- walks the five review mechanisms in sequence
;; instead of leaving it to a checklist you trust yourself to remember.
;; Each step opens the right place and states the judgment call; the tool
;; can force the sequence, not make the calls that still need a human.
(defun momo/org-weekly-review--inbox ()
  "Open gtd/inbox.org for processing, the first weekly-review step."
  (find-file (expand-file-name "gtd/inbox.org" momo-capture-directory))
  (goto-char (point-min))
  (message "Refile each entry (C-c C-w) into tasks/projects/someday/waiting."))

(defun momo/org-weekly-review--tags ()
  "Report open tasks.org TODOs missing a domain tag."
  (let ((untagged '())
        (file (expand-file-name "gtd/tasks.org" momo-capture-directory)))
    (with-current-buffer (find-file-noselect file)
      (org-map-entries
       (lambda ()
         (unless (seq-some (lambda (tag) (member tag (momo/org-domain-tags)))
                            (org-get-tags nil nil))
           (push (org-get-heading t t t t) untagged)))
       "TODO=\"TODO\""))
    (find-file file)
    (message (if untagged
                 (format "Untagged tasks: %s" (string-join (nreverse untagged) "; "))
               "Every open task in tasks.org has a domain tag."))))

(defun momo/org-weekly-review--clock ()
  "Open tasks.org to compare clocked time against effort estimates."
  (find-file (expand-file-name "gtd/tasks.org" momo-capture-directory))
  (message "Compare clocked time against Effort estimates (C-c C-x C-c for column view)."))

(defun momo/org-weekly-review--waiting ()
  "Open waiting.org to review stalled follow-ups."
  (find-file (expand-file-name "gtd/waiting.org" momo-capture-directory))
  (message "Anything here ready to move back to tasks.org, or genuinely still stalled?"))

(defun momo/org-weekly-review--deadlines ()
  "Open the combined agenda+alltodo view to check deadlines."
  (org-agenda nil "n"))

(defun momo/org-weekly-review--domains ()
  "Report domain notes sorted oldest-modified first, to surface staleness."
  (let* ((dir (expand-file-name "domains" momo-capture-directory))
         (sorted (sort (directory-files-recursively dir "\\.org$")
                        (lambda (a b)
                          (time-less-p (file-attribute-modification-time (file-attributes a))
                                        (file-attribute-modification-time (file-attributes b)))))))
    (message "Oldest-touched domain notes first: %s"
             (string-join
              (mapcar (lambda (f) (file-relative-name f dir)) (seq-take sorted 5))
              "; "))))

;; Idea -> Zettelkasten promotion.  gtd/ideas.org is the fleeting-note
;; stage; a permanent note is atomic, in your own words, linked rather
;; than filed.  The tool builds the structure (new node, ID, removal
;; from ideas.org) and hands you the empty node to actually write --
;; synthesis stays a human step on purpose.
(defun momo/org-idea-promote-to-roam (title)
  "Create a new roam node file titled TITLE and open it for editing.
Returns the new file's path."
  (let* ((slug (org-roam-node-slug (org-roam-node-create :title title)))
         (file (expand-file-name (format "%s.org" slug) momo-roam-directory)))
    (with-current-buffer (find-file-noselect file)
      (when (= (buffer-size) 0)
        (insert (format "#+title: %s\n\n" title))
        (goto-char (point-min))
        (org-id-get-create)
        (goto-char (point-max))
        (save-buffer)))
    (find-file file)
    file))

(defun momo/org-weekly-review--ideas ()
  "Walk gtd/ideas.org, resolving each fleeting note in turn.
Per entry: (d)iscard removes it, (a)ctionable refiles it into the
normal GTD flow (the domain-tag hook still fires), (p)romote creates
a linked permanent note in roam/ and removes the fleeting version,
(s)kip leaves it for next time."
  (let ((file (expand-file-name "gtd/ideas.org" momo-capture-directory)))
    (with-current-buffer (find-file-noselect file)
      (goto-char (point-min))
      (while (re-search-forward "^\\* " nil t)
        (org-back-to-heading t)
        (let* ((title (org-get-heading t t t t))
               (choice (read-char-choice
                        (format "Idea: %s -- (d)iscard (a)ctionable (p)romote (s)kip? " title)
                        '(?d ?a ?p ?s))))
          (pcase choice
            (?d (org-cut-subtree) (save-buffer))
            (?a (call-interactively #'org-refile) (save-buffer))
            (?p (org-cut-subtree)
                (save-buffer)
                (momo/org-idea-promote-to-roam title)
                (set-buffer (find-file-noselect file)))
            (_ (end-of-line))))))
    (find-file file)))

(defvar momo/org-weekly-review-steps
  '(("Process the inbox" . momo/org-weekly-review--inbox)
    ("Check tagging on tasks.org" . momo/org-weekly-review--tags)
    ("Resolve fleeting ideas (discard/actionable/promote)" . momo/org-weekly-review--ideas)
    ("Compare clocktable vs effort" . momo/org-weekly-review--clock)
    ("Review waiting.org" . momo/org-weekly-review--waiting)
    ("Check agenda deadlines" . momo/org-weekly-review--deadlines)
    ("Scan domain notes for staleness" . momo/org-weekly-review--domains))
  "Ordered (label . function) steps for `momo/org-weekly-review'.")

(defun momo/org-weekly-review ()
  "Walk the GTD weekly review in sequence.
Inbox, tag-check, clock-vs-effort, waiting, deadlines, domain
staleness -- one step at a time instead of a checklist trusted to
memory."
  (interactive)
  (dolist (step momo/org-weekly-review-steps)
    (when (y-or-n-p (format "Review step: %s -- proceed? " (car step)))
      (funcall (cdr step)))))

(provide 'org-config)
;;; org-config.el ends here
