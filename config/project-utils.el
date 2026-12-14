;;; project-utils.el --- Project creation utilities -*- lexical-binding: t; -*-

(defun momo/new-project ()
  "Create a new project using the supported facilities of Momomacs."
  (interactive)
  (let* ((options-and-functions
          (list
           '("Software (env/src/tests/dev)" . momo/new-software-project)
	   (when (package-installed-p 'java-mode)
	     '("Java" . momo/new-java-project))
           (when (package-installed-p 'racket-mode)
             '("Racket" . momo/new-racket-project))
           (when (executable-find (if (boundp 'packwiz-executable)
                                      packwiz-executable
                                    "packwiz"))
             '("Modpack (packwiz)" . momo/new-packwiz-project))))
         (filtered-options-and-functions (seq-filter #'identity options-and-functions))
         (options (mapcar #'car filtered-options-and-functions))
         (project-type (completing-read "Project Type: " options))
         (project-func (cdr (assoc project-type filtered-options-and-functions))))
    (when project-func
      (funcall project-func))))

(defun momo/normalize-slug (s)
  "Normalize S to this system's naming convention: lowercase,
hyphen-separated, no spaces -- \"the same way Scheme is cased.\""
  (let* ((down (downcase s))
         (hyphenated (replace-regexp-in-string "[^a-z0-9]+" "-" down)))
    (replace-regexp-in-string "\\(^-+\\|-+$\\)" "" hyphenated)))

(defun momo/project--git-init-and-commit (dir message)
  "Init a git repo at DIR (if not already one) and make an initial
commit.  No global git identity exists on this machine, so this sets
Samuel's identity locally for the new repo, the same identity already
approved for use in Documents/Org."
  (let ((default-directory dir))
    (unless (file-directory-p (expand-file-name ".git" dir))
      (call-process "git" nil nil nil "init"))
    (call-process "git" nil nil nil "config" "user.name" "Samuel Willey")
    (call-process "git" nil nil nil "config" "user.email" "samuel@thewilley.family")
    (call-process "git" nil nil nil "add" "-A")
    (call-process "git" nil nil nil "commit" "-m" message)))

(defun momo/new-software-project ()
  "Scaffold a new software project in the env/src/tests/dev shape
\(roam/tropin-project-shape.org) and register it as actionable work in
one action: a single gtd/projects.org heading, tagged by domain -- no
separate domain-file entry, per this system's single-representation
model.  Lands as a real repo nested inside the chosen owner's domain
folder under ~/Self/, alongside that domain's notes."
  (interactive)
  (let* ((name (read-string "Project name: "))
         (domain (completing-read "Domain (subject tag): " (momo/org-domain-tags) nil t))
         (suggested-owner (if (member domain '("momo_softworks" "momo_computing"))
                               "momo-softworks" "personal"))
         (owner (completing-read "Owner (domain folder under ~/Self/): "
                                  '("momo-softworks" "personal") nil t suggested-owner))
         (slug (momo/normalize-slug name))
         (project-dir (expand-file-name slug (expand-file-name owner momo-capture-directory))))
    (when (file-exists-p project-dir)
      (user-error "Project directory already exists: %s" project-dir))
    (dolist (entry '(("env" . "Dependency and environment setup (manifest, lockfiles, etc.).")
                      ("src" . "Primary source, subdivided by subsystem/language as the project grows.")
                      ("tests" . "Mirrors src/ 1:1 -- same relative path, `-test' suffix on the filename.")
                      ("dev" . "REPL scratch, benchmarks, profiling -- things useful in development that must never ship.")
                      ("doc" . "Documentation.")))
      (let ((subdir (expand-file-name (car entry) project-dir)))
        (make-directory subdir t)
        (with-temp-file (expand-file-name "README.md" subdir)
          (insert (format "# %s\n\n%s\n" (car entry) (cdr entry))))))
    (with-temp-file (expand-file-name ".gitignore" project-dir)
      (insert "target/\ntmp/\n"))
    (with-temp-file (expand-file-name "README.md" project-dir)
      (insert (format "# %s\n" name)))
    (momo/project--git-init-and-commit project-dir "Scaffold project (env/src/tests/dev)")
    (momo/org-new-project name domain)
    (message "Scaffolded %s at %s (owner: %s), registered in gtd/projects.org tagged %s."
             name project-dir owner domain)
    project-dir))

(defun momo/new-school-course (course-name)
  "Scaffold a new course: resources/work/submissions under
~/Self/school/<slug>/, plus a course note directly in ~/Self/school/
and a notes.org at the course root cross-linking the two.  Not part of
`momo/new-project' -- a course isn't a code-project type."
  (interactive (list (read-string "Course name: ")))
  (let* ((slug (momo/normalize-slug course-name))
         (course-dir (expand-file-name slug (expand-file-name "school" momo-capture-directory)))
         (domain-file (expand-file-name (format "school/%s.org" slug) momo-capture-directory)))
    (when (file-exists-p course-dir)
      (user-error "Course directory already exists: %s" course-dir))
    (when (file-exists-p domain-file)
      (user-error "Domain note already exists: %s" domain-file))
    (dolist (entry '(("resources" . "Given-to-you material: slides, readings, provided files.")
                      ("work" . "Self-contained authored projects/notes, kept whole.")
                      ("submissions" . "What was actually turned in.")))
      (let ((subdir (expand-file-name (car entry) course-dir)))
        (make-directory subdir t)
        (with-temp-file (expand-file-name "README.md" subdir)
          (insert (format "# %s\n\n%s\n" (car entry) (cdr entry))))))
    (with-temp-file (expand-file-name "notes.org" course-dir)
      (insert (format "#+TITLE: %s\nSee [[file:%s][domain note]] for status/context.\n"
                       course-name domain-file)))
    (with-temp-file domain-file
      (insert (format "#+TITLE: %s\n#+FILETAGS: :school:\n\n* What this is\n\nCourse material: [[file:%s][%s]]\n\n* Open\n\n"
                       course-name course-dir course-dir)))
    (message "Scaffolded course %s at %s, domain note at %s." course-name course-dir domain-file)
    course-dir))

(defun momo/new-racket-project ()
  (let* ((project-name (completing-read "Project Name:" '())))
    (mkdir (concat momo-capture-directory "/" project-name))
    (make-empty-file (concat momo-capture-directory "/" project-name "/main.scm"))))

(defun momo/new-packwiz-project ()
  "Create a new packwiz modpack project and initialise it natively."
  (let* ((project-name (read-string "Modpack Name: "))
         (dir (expand-file-name project-name momo-capture-directory)))
    (make-directory dir t)
    (packwiz-init dir)))

(defun momo/new-java-project ()
  (let* ((options-and-functions
	  (list
	   '("Gradle" . momo/new-java-gradle-project)
	   '("Minecraft" . momo/new-java-minecraft-project)))
	 (options (mapcar #'car options-and-functions))
	 (project-type (completing-read "Project Type:" options))
	 (project-func (cdr (assoc project-type options-and-functions))))
    (when project-func
      (funcall project-func))))

(defun momo/new-java-gradle-project ()
  (let* ((project-name (completing-read "Project Name:" '())))
    (mkdir (concat momo-capture-directory "/" project-name))
    ))

(defun momo/new-java-minecraft-project ()
  (let* ((project-name (completing-read "Project Name:" '())))
    (mkdir (concat momo-capture-directory "/" project-name))
    ))

;;; ---------------------------------------------------------------------------
;;; Project REPL convention
;;; ---------------------------------------------------------------------------
;; Any project can opt in by adding to .dir-locals.el:
;;
;;   ((nil . ((momo/repl-backend . geiser)
;;            (momo/geiser-repl-command . "make geiser-server")
;;            (momo/geiser-repl-socket  . "/tmp/my-project.sock"))))
;;
;; or, for Arei/Ares:
;;
;;   ((nil . ((momo/repl-backend . arei)
;;            (momo/arei-repl-command . "make ares-server")
;;            (momo/arei-repl-port-file . ".nrepl-port"))))
;;
;; `momo/repl-backend'       Either `geiser' or `arei' (defaults to `geiser').
;; `momo/*-repl-command'     Shell command that starts the backend server.
;; `momo/geiser-repl-socket' Unix socket path for Geiser to connect to.
;; `momo/arei-repl-port-file' nREPL port file written by guile-ares-rs.
;;
;; Backwards-compatible variables still work:
;; `momo/repl-command' and `momo/repl-socket' mean the Geiser command/socket.
;;
;; Then `M-x momo/project-repl-start' does everything.

(defvar momo/repl-backend nil
  "Project REPL backend selected by .dir-locals.el.")
(defvar momo/repl-command nil
  "Backward-compatible project REPL command.")
(defvar momo/repl-socket nil
  "Backward-compatible Geiser project REPL socket.")
(defvar momo/geiser-repl-command nil
  "Project command that starts a Geiser socket REPL.")
(defvar momo/geiser-repl-socket nil
  "Project Unix socket path for Geiser.")
(defvar momo/arei-repl-command nil
  "Project command that starts an Ares nREPL server.")
(defvar momo/arei-repl-port-file nil
  "Project .nrepl-port path for Arei/Ares auto-connect.")

(put 'momo/repl-backend 'safe-local-variable
     (lambda (value) (memq value '(geiser arei))))
(put 'momo/repl-command 'safe-local-variable #'stringp)
(put 'momo/repl-socket 'safe-local-variable #'stringp)
(put 'momo/geiser-repl-command 'safe-local-variable #'stringp)
(put 'momo/geiser-repl-socket 'safe-local-variable #'stringp)
(put 'momo/arei-repl-command 'safe-local-variable #'stringp)
(put 'momo/arei-repl-port-file 'safe-local-variable #'stringp)

(defun momo/project-repl--dir-local (symbol)
  "Return SYMBOL's value from `dir-local-variables-alist'."
  (alist-get symbol dir-local-variables-alist))

(defun momo/project-repl--await-geiser-connect (socket attempts)
  "Poll for SOCKET; call `geiser-connect-local' once it appears."
  (cond
   ((file-exists-p socket)
    (geiser-connect-local 'guile socket)
    (message "momo/project-repl: Geiser connected ✓"))
   ((> attempts 0)
    (run-with-timer 1 nil #'momo/project-repl--await-geiser-connect socket (1- attempts)))
   (t
    (message "momo/project-repl: timed out waiting for %s" socket))))

(defun momo/project-repl--await-arei-connect (port-file attempts)
  "Poll for PORT-FILE; call `sesman-start' for Arei once it appears."
  (cond
   ((or (not port-file) (file-exists-p port-file))
    (require 'arei)
    (unless (bound-and-true-p arei-mode)
      (arei-mode 1))
    (if (sesman-current-session 'Arei)
        (message "momo/project-repl: Arei already connected ✓")
      (sesman-start)
      (message "momo/project-repl: Arei connected ✓")))
   ((> attempts 0)
    (run-with-timer 1 nil #'momo/project-repl--await-arei-connect port-file (1- attempts)))
   (t
    (message "momo/project-repl: timed out waiting for %s" port-file))))

(defun momo/project-repl-start ()
  "Start this project's REPL server and connect the selected backend.
Reads project-local variables from `.dir-locals.el' via
`dir-local-variables-alist'."
  (interactive)
  (let* ((backend (or (momo/project-repl--dir-local 'momo/repl-backend) 'geiser))
         (cmd (pcase backend
                ('arei (or (momo/project-repl--dir-local 'momo/arei-repl-command)
                           (momo/project-repl--dir-local 'momo/repl-command)))
                ('geiser (or (momo/project-repl--dir-local 'momo/geiser-repl-command)
                             (momo/project-repl--dir-local 'momo/repl-command)))
                (_ (user-error "Unknown momo/repl-backend: %S" backend))))
         (geiser-socket (or (momo/project-repl--dir-local 'momo/geiser-repl-socket)
                            (momo/project-repl--dir-local 'momo/repl-socket)))
         (project-root (when-let* ((project (project-current)))
                         (project-root project)))
         (arei-port-file-raw (or (momo/project-repl--dir-local 'momo/arei-repl-port-file)
                                 ".nrepl-port"))
         (arei-port-file (and arei-port-file-raw
                              (expand-file-name arei-port-file-raw
                                                (or project-root default-directory)))))
    (unless cmd
      (user-error "No project REPL command for backend %S -- add it to .dir-locals.el" backend))
    (pcase backend
      ('geiser (when geiser-socket (ignore-errors (delete-file geiser-socket))))
      ('arei (when arei-port-file (ignore-errors (delete-file arei-port-file)))))
    ;; Launch in the background: save-window-excursion prevents eat from
    ;; stealing the current window. Rename so `M-x eat' still opens fresh.
    (let ((buf (save-window-excursion (eat cmd))))
      (when (buffer-live-p buf)
        (with-current-buffer buf
          (rename-buffer "*momo/project-repl*" t))))
    (pcase backend
      ('geiser
       (if geiser-socket
           (progn
             (message "momo/project-repl: waiting for Geiser socket...")
             (run-with-timer 1 nil #'momo/project-repl--await-geiser-connect geiser-socket 20))
         (message "momo/project-repl: Geiser server started (no socket declared, skipping auto-connect)")))
      ('arei
       (message "momo/project-repl: waiting for Ares nREPL port...")
       (run-with-timer 1 nil #'momo/project-repl--await-arei-connect arei-port-file 20)))))

(provide 'project-utils)
;;; project-utils.el ends here
