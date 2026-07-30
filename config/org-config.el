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

;; `%s' in `org-archive-location' only ever expands to the bare file
;; name, never the path -- so two files with the same basename in
;; different domains (there are already two: both momo-softworks/ and
;; momo-computing/ have a meeting-notes.org, and both guix/ and
;; momo-computing/ have a systems.org) collide into the exact same
;; archive target, silently interleaving two domains' completed items.
;; Fix it structurally rather than relying on remembering to avoid
;; duplicate basenames: compute a location from the file's full path
;; relative to `momo-capture-directory' instead, so it can't collide by
;; construction.
(defun momo/org-archive-location-for-buffer ()
  "Collision-proof archive location, unique per source file's full
relative path under `momo-capture-directory' rather than just its
bare basename.  Keeps the `.org' extension as part of the flattened
name, matching Org's own default convention (`Projects.org' archives
to `Projects.org_archive', extension kept, `_archive' appended after)
-- so the result is still recognized as an Org file by anything that
pattern-matches on that suffix."
  (if (and buffer-file-name (string-prefix-p momo-capture-directory buffer-file-name))
      (let* ((rel (file-relative-name buffer-file-name momo-capture-directory))
             (flat (replace-regexp-in-string "/" "--" rel)))
        (concat (expand-file-name "gtd/archive/" momo-capture-directory) flat "_archive::"))
    org-archive-location))

(defun momo/org-archive-location-advice (orig-fn &rest args)
  "Rebind `org-archive-location' to a collision-proof value for the
duration of an archive command."
  (let ((org-archive-location (momo/org-archive-location-for-buffer)))
    (apply orig-fn args)))

(advice-add 'org-archive-subtree :around #'momo/org-archive-location-advice)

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

(defconst momo/org-domain-directories
  '("momo-computing" "momo-softworks" "church" "school" "minecraft"
    "hobbies" "guix" "personal")
  "Top-level domain directories directly under `momo-capture-directory'.
Each one holds its own notes and, for some domains, real project repos
nested one level inside.  Agenda scanning only looks at each domain's
own top-level `.org' files -- never recursing into a nested repo,
which would otherwise pull random `.org' files buried inside code
projects into the agenda as noise.")

;; Agenda scope: every GTD list + every domain's own top-level notes +
;; any project files whitelisted via `momo-external-org-files' (nested
;; inside a project subdirectory the shallow domain scan won't reach).
;; Deliberately excludes `gtd/archive/' (done/dead items), `external/'
;; (not Samuel's own domains -- includes the twin's schedule, kept for
;; reference but never his agenda to track), and every nested code
;; repo's internals.
(defun momo/org-agenda-file-usable-p (file)
  "Return non-nil when FILE is a real Org file worth scanning.
Excludes Emacs lock symlinks (`.#foo.org') and auto-save droppings
(`#foo.org'): both share the `.org' suffix, so the `directory-files'
regexps below happily match them.  This matters beyond noise -- a stale
`.#foo.org' left behind by a crashed/killed Emacs is a *dangling*
symlink (its target names a now-dead PID).  Org's startup agenda-file
check then prompts [R]emove/[A]bort on it, and the `Abort' signals an
error; under EXWM that error aborts startup before the window manager
comes up, leaving Emacs stuck as a bare frame.  The trailing
`file-exists-p' (which follows symlinks to their target) drops such
dangling locks outright, and the prefix checks also cover a lock that
happens to still point at a live file."
  (let ((name (file-name-nondirectory file)))
    (and (not (string-prefix-p ".#" name))
         (not (string-prefix-p "#" name))
         (file-exists-p file))))

(defun momo/org-agenda-file-list ()
  "Compute Org's full agenda/TODO scan list."
  (let ((skip-archive-p
         (lambda (dir)
           (not (string-equal (file-name-nondirectory (directory-file-name dir))
                               "archive")))))
    (seq-filter
     #'momo/org-agenda-file-usable-p
     (append
      (directory-files-recursively
       (expand-file-name "gtd" momo-capture-directory) "\\.org$" nil skip-archive-p)
      (directory-files-recursively
       (expand-file-name "roam" momo-capture-directory) "\\.org$")
      (apply #'append
             (mapcar (lambda (dom)
                       (directory-files (expand-file-name dom momo-capture-directory)
                                         t "\\.org$"))
                     momo/org-domain-directories))
      momo-external-org-files))))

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
  (let* ((files (apply #'append
                        (mapcar (lambda (dom)
                                  (directory-files
                                   (expand-file-name dom momo-capture-directory)
                                   t "\\.org$"))
                                momo/org-domain-directories)))
         (sorted (sort files
                       (lambda (a b)
                         (time-less-p (file-attribute-modification-time (file-attributes a))
                                      (file-attribute-modification-time (file-attributes b)))))))
    (message "Oldest-touched domain notes first: %s"
             (string-join
              (mapcar (lambda (f) (file-relative-name f momo-capture-directory)) (seq-take sorted 5))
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

;; Staggered review cadence -- what "no decided cadence" actually turns
;; into: a recurring task with three escalating checkpoints (later
;; today, tomorrow, end of week) instead of one all-or-nothing due
;; date.  You can defer forward through the sequence, but end of week
;; is the floor -- from there it's run the review now, or make an
;; explicit real commitment (a genuine `org-schedule' to a real date),
;; not another free slide.
(defconst momo/org-review-heading "Weekly review"
  "Exact heading text of the recurring review task in gtd/tasks.org.")

(defun momo/org-review--set-scheduled (date-string &optional repeater)
  "Set SCHEDULED on the entry at point to DATE-STRING (e.g.
\"2026-08-02\"), appending REPEATER (e.g. \"+1w\") if given.  Neither
`org-schedule' nor `org-add-planning-info' preserve a repeater cookie
passed as part of the time string, so this edits the planning line
directly after the fact."
  (org-add-planning-info 'scheduled date-string)
  (when repeater
    (save-excursion
      (org-back-to-heading t)
      (forward-line 1)
      (when (looking-at "^\\(\\s-*SCHEDULED: <[0-9-]+ [A-Za-z]+\\)>")
        (replace-match (concat (match-string 1) " " repeater ">"))))))

(defun momo/org-review--next-sunday ()
  "Date string (YYYY-MM-DD) for the coming Sunday; today counts if
today is already Sunday."
  (let* ((dow (nth 6 (decode-time)))
         (days-ahead (mod (- 7 dow) 7)))
    (format-time-string "%Y-%m-%d" (time-add (current-time) (days-to-time days-ahead)))))

(defun momo/org-review--tomorrow ()
  "Date string (YYYY-MM-DD) for tomorrow."
  (format-time-string "%Y-%m-%d" (time-add (current-time) (days-to-time 1))))

(defun momo/org-review--today ()
  "Date string (YYYY-MM-DD) for today."
  (format-time-string "%Y-%m-%d"))

(defun momo/org-review--find ()
  "Move point to the review heading in gtd/tasks.org, creating a
weekly-repeating one (next Sunday, +1w) if it doesn't exist yet.
Returns the buffer, with point left on the heading."
  (let ((file (expand-file-name "gtd/tasks.org" momo-capture-directory)))
    (with-current-buffer (find-file-noselect file)
      (goto-char (point-min))
      (unless (re-search-forward
               (format "^\\*+ TODO %s$" (regexp-quote momo/org-review-heading)) nil t)
        (goto-char (point-max))
        (unless (or (bobp) (bolp)) (insert "\n"))
        (insert (format "* TODO %s\n" momo/org-review-heading))
        (forward-line -1)
        (momo/org-review--set-scheduled (momo/org-review--next-sunday) "+1w")
        (save-buffer)
        (goto-char (point-min))
        (re-search-forward (format "^\\*+ TODO %s$" (regexp-quote momo/org-review-heading))))
      (org-back-to-heading t)
      (current-buffer))))

(defun momo/org-review-checkpoint ()
  "Handle the weekly review when it comes up: run it now, or defer to
the next checkpoint in the fixed sequence (later today -> tomorrow ->
end of week).  At end of week, no more free deferral is offered --
only run now, or an explicit `org-schedule' to a real date (a genuine
commitment, not another slide)."
  (interactive)
  (with-current-buffer (momo/org-review--find)
    (let* ((stage (org-entry-get nil "REVIEW_STAGE"))
           (options (pcase stage
                      ((or 'nil "") '("Run now" "Later today" "Tomorrow" "End of week"))
                      ("today" '("Run now" "Tomorrow" "End of week"))
                      ("tomorrow" '("Run now" "End of week"))
                      (_ '("Run now" "Schedule a specific date"))))
           (choice (completing-read
                    (format "Weekly review (checkpoint: %s): " (if (or (null stage) (string= stage "")) "none yet" stage))
                    options nil t)))
      (pcase choice
        ("Run now"
         (momo/org-weekly-review)
         (org-back-to-heading t)
         (org-entry-delete nil "REVIEW_STAGE")
         (org-todo "DONE"))
        ("Later today"
         (momo/org-review--set-scheduled (momo/org-review--today) "+1w")
         (org-set-property "REVIEW_STAGE" "today"))
        ("Tomorrow"
         (momo/org-review--set-scheduled (momo/org-review--tomorrow) "+1w")
         (org-set-property "REVIEW_STAGE" "tomorrow"))
        ("End of week"
         (momo/org-review--set-scheduled (momo/org-review--next-sunday) "+1w")
         (org-set-property "REVIEW_STAGE" "end-of-week"))
        ("Schedule a specific date"
         (call-interactively #'org-schedule)
         (org-set-property "REVIEW_STAGE" "committed")))
      (save-buffer))))

(provide 'org-config)
;;; org-config.el ends here
