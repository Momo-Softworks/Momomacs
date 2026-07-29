;;; kawa.el --- Kawa Scheme (geiser-kawa) for Momo Softworks modding -*- lexical-binding: t; -*-

;;; Commentary:
;; Kawa Scheme support for Minecraft 1.7.10 modding with geiser-kawa.
;;
;; geiser-kawa is the Momo-Softworks fork at ~/Self/external/Geiser/geiser-kawa.
;; It provides geiser-kawa-connect (proper Geiser connection to a running
;; REPL) and geiser-kawa-java-location (M-. to Java definitions).

;;; Code:

(defvar momo/geiser-kawa-dir (expand-file-name "~/Self/external/Geiser/geiser-kawa")
  "Root of the geiser-kawa checkout (Momo-Softworks fork).
NOTE: this path was already stale before today's migration (pointed at
a location that never actually existed, ~/Projects/geiser-kawa instead
of ~/Projects/external/Geiser/geiser-kawa) -- silently guarded by the
`file-directory-p' check below, so it just no-op'd rather than
erroring.  Also worth a closer look separately: this module's
elisp-dir/deps-jar loading logic assumes a Maven-built jar, but
`packages/geiser-kawa.scm' documents V2 as a pure-Scheme backend with
no Java middleware or Maven build -- this may be stale in a way beyond
just the path.")

(with-eval-after-load 'geiser
  (let ((elisp-dir (expand-file-name "elisp" momo/geiser-kawa-dir))
        (deps-jar  (expand-file-name
                    "target/kawa-geiser-0.1-SNAPSHOT-jar-with-dependencies.jar"
                    momo/geiser-kawa-dir)))
    (if (not (file-directory-p elisp-dir))
        (message "kawa.el: geiser-kawa checkout not found at %s -- skipping"
                 momo/geiser-kawa-dir)
      (add-to-list 'load-path elisp-dir)
      (when (require 'geiser-kawa nil t)
        (setq geiser-kawa-use-included-kawa t)
        (if (file-exists-p deps-jar)
            (setq geiser-kawa-deps-jar-path deps-jar)
          (message "kawa.el: geiser-kawa deps jar missing -- run ./mvnw package in %s"
                   momo/geiser-kawa-dir))))))

(provide 'momo-kawa)
;;; kawa.el ends here
