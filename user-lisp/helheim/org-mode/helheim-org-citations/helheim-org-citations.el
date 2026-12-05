;;; helheim-org-citations.el      -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Bibliography management with https://github.com/emacs-citar/citar on
;; top of native Org Cite (`org-cite'):
;;
;;   [cite:@knuth1984]            ; a citation is plain Org syntax
;;
;; Citar is the Org Cite insert / follow / activate processor, so the
;; usual Org commands use it: `org-cite-insert' picks references with
;; Vertico, and "g x" (`org-open-at-point') on a citation offers its
;; PDF, notes and links.
;;
;; Optional integrations, enabled only when the matching Helheim module is
;; loaded:
;;
;; - helheim-org-node -> reference notes are org-node nodes, linked to the
;;                       citekey through the ROAM_REFS property
;;                       (https://github.com/krisbalintona/citar-org-node).
;; - helheim-embark   -> Embark actions on citations and citekeys
;;                       (`citar-embark-mode').
;;
;;; Keybindings

(defvar-keymap helheim-org-citations-map
  :prefix 'helheim-org-citations-map
  "p"  '("open reference" . citar-open)
  "f"  '("open reference files" . citar-open-files)
  "n"  '("open reference notes" . citar-open-notes)
  "l"  '("open reference links" . citar-open-links)
  "e"  '("open bibliography entry" . citar-open-entry)
  "r"  '("insert formatted reference" . citar-insert-reference))

(setup citar
  ;; <leader>
  (:global-bind
    "C-c n p"  '("papers" . helheim-org-citations-map)))

(setup org
  (with-eval-after-load 'org-keys
    (require 'helheim-org-keys)
    ;; ",i" — the insert prefix of helheim-org.
    (:keymap helheim-org-insert-map
      (:bind
        "c"  '("citation" . org-cite-insert)))))

;;; Config

;; Org may not be loaded yet, and `org-directory' is not autoloaded.
;; Same default as Org's.
(defvar org-directory "~/org")

(setup oc
  ;; Only if it exists: citar signals an error for a missing bibliography.
  (let ((bib (expand-file-name "references.bib" org-directory)))
    (when (file-exists-p bib)
      (:setopt org-cite-global-bibliography (list bib)))))

(setup citar
  (:install t)
  (:setopt citar-bibliography (bound-and-true-p org-cite-global-bibliography)
           ;; PDFs and other files, named after the citekey: "knuth1984.pdf".
           citar-library-paths (list (expand-file-name "library/" org-directory))
           ;; Only documents: Org-noter notes "knuth1984.org" next to the PDF
           ;; are not reference files.
           citar-library-file-extensions '("pdf" "djvu" "epub" "ps" "html")
           ;; Used for notes only when helheim-org-node is not loaded.
           citar-notes-paths (list (expand-file-name "references/" org-directory))
           org-cite-insert-processor 'citar
           org-cite-follow-processor 'citar
           org-cite-activate-processor 'citar)
  ;; Complete citekeys after "@" in Org buffers with Corfu.
  (:hook org-mode-hook helheim-org-citations-capf-setup))

(defun helheim-org-citations--follow-global-bibliography (_symbol value operation where)
  "Set `citar-bibliography' to VALUE of `org-cite-global-bibliography'.
Only while it still equals the old value, i.e. the user did not set it."
  (when (and (eq operation 'set)
             (null where)
             (boundp 'citar-bibliography)
             (equal (default-value 'citar-bibliography)
                    (and (boundp 'org-cite-global-bibliography)
                         (default-value 'org-cite-global-bibliography))))
    (set-default 'citar-bibliography value)))

;; Citar does not read `org-cite-global-bibliography'; keep the copy above in
;; sync when the user changes it after this module is loaded.
(add-variable-watcher 'org-cite-global-bibliography
                      #'helheim-org-citations--follow-global-bibliography)

(defun helheim-org-citations-capf ()
  "Complete the citekey at point with `citar-capf'.
Only after an \"@\", so citar is not loaded by other completions."
  (when (looking-back "@[^][ \t\n;@]*" (line-beginning-position))
    (citar-capf)))

(defun helheim-org-citations-capf-setup ()
  "Add `helheim-org-citations-capf' to the local completion functions.
Unlike `citar-capf-setup', this does not load citar."
  (add-hook 'completion-at-point-functions #'helheim-org-citations-capf nil t))

;;;; org-node

(with-eval-after-load 'helheim-org-node
  (setup citar-org-node
    (with-eval-after-load 'org-keys
      (:keymap helheim-org-insert-map
        (:bind
          "r"  '("add reference to node" . citar-org-node-add-refs))))
    (:keymap helheim-org-citations-map
      (:bind
        "o"  '("open node's references" . citar-org-node-open-resource))))
  ;; Register org-node as citar's notes backend once both are loaded.
  (setup citar-org-node
    (:install citar-org-node :host github :repo "krisbalintona/citar-org-node")
    (:after citar org-node)
    (:require t)
    (:blackout t)
    (citar-org-node-mode))
  ;; citar-org-node opens notes with `org-node--goto', an obsolete alias that
  ;; warns on first use and that org-node drops after May 2026.
  (with-eval-after-load 'org-node
    (when (and (fboundp 'org-node-goto)
               (or (not (fboundp 'org-node--goto))
                   (get 'org-node--goto 'byte-obsolete-info)))
      (defalias 'org-node--goto #'org-node-goto))))

;;;; Embark

(with-eval-after-load 'helheim-embark
  (setup citar-embark
    (:install t)
    (:after citar embark)
    (:require t)
    (:blackout citar-embark-mode)
    (citar-embark-mode)))

;;; .
(provide 'helheim-org-citations)
;;; helheim-org-citations.el ends here
