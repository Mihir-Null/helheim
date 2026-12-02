;;; helheim-org-tasks.el          -*- lexical-binding: t; no-byte-compile: t -*-
;;; Commentary:
;;
;; Task dependencies with https://www.nongnu.org/org-edna-el/ and Kanban
;; boards with https://github.com/gizmomogwai/org-kanban
;;
;; Dependencies are stored in native Org properties:
;;
;;   :BLOCKER: ids(20250322T131856)            ; can't be DONE before that task
;;   :TRIGGER: ids(20250322T131856) todo!(NEXT) ; when DONE, set that task NEXT
;;
;; Org itself respects BLOCKER: `org-todo' refuses to mark a blocked task
;; DONE and the agenda dims blocked tasks (`org-agenda-dim-blocked-tasks').
;;
;;; Keybindings

(defvar-keymap helheim-org-tasks-dependencies-map
  :prefix 'helheim-org-tasks-dependencies-map
  "b"  '("add blocker (prerequisite)" . helheim-org-tasks-add-blocker)
  "t"  '("add trigger" . helheim-org-tasks-add-trigger)
  "p"  '("show prerequisites" . helheim-org-tasks-blockers)
  "d"  '("show dependents" . helheim-org-tasks-dependents)
  "e"  '("edit blockers and triggers" . org-edna-edit))

(defvar-keymap helheim-org-tasks-kanban-map
  :prefix 'helheim-org-tasks-kanban-map)

(setup org
  (with-eval-after-load 'org-keys
    (require 'helheim-org-keys)
    (:keymap org-mode-map
      ;; <local-leader>
      (:bind :state normal
        ", d"  '("dependencies" . helheim-org-tasks-dependencies-map)
        ", k"  '("kanban" . helheim-org-tasks-kanban-map)))))

(setup org-agenda
  (:after-load
    (:keymap org-agenda-mode-map
      (:bind
        ", d"  '("dependencies" . helheim-org-tasks-dependencies-map)))))

;;; Config

(setup org-edna
  (:install t)
  (:after org)
  (:require t)
  (org-edna-mode))

;; Agenda views: "C-c n a b" — blocked tasks, "C-c n a B" — actionable ones.
(setup org-agenda
  (:after-load
    (dolist (cmd '(("b" "Blocked tasks" alltodo ""
                    ((org-agenda-overriding-header "Blocked tasks")
                     (org-agenda-dim-blocked-tasks nil)
                     (org-agenda-skip-function
                      #'helheim-org-tasks-skip-unless-blocked)))
                   ("B" "Actionable tasks (not blocked)" alltodo ""
                    ((org-agenda-overriding-header "Actionable tasks")
                     (org-agenda-skip-function
                      #'helheim-org-tasks-skip-if-blocked)))))
      (unless (assoc (car cmd) org-agenda-custom-commands)
        (add-to-list 'org-agenda-custom-commands cmd t)))))

;;;; Kanban

;; org-kanban requires Emacs 31. On older Emacs the kanban keys explain that.
(if (< emacs-major-version 31)
    (keymap-set helheim-org-tasks-kanban-map "<t>"
                'helheim-org-tasks-kanban-unavailable)
  (setup org-kanban
    (:install t)
    (:command org-kanban/next
              org-kanban/prev
              org-kanban/shift)
    (:keymap helheim-org-tasks-kanban-map
      (:bind
        "i"  '("insert board here" . org-kanban/initialize-here)
        "I"  '("insert board at top" . org-kanban/initialize)
        "c"  '("configure board" . org-kanban/configure-block)
        "u"  '("update board" . org-dblock-update)
        "l"  '("next state" . org-kanban/next)
        "h"  '("previous state" . org-kanban/prev)
        "s"  '("shift (h/l, j/k)" . org-kanban/shift)))))

;;; .
(provide 'helheim-org-tasks)
;;; helheim-org-tasks.el ends here
