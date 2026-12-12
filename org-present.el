;;; org-present.el --- Minimalist presentation minor-mode for Emacs org-mode  -*- lexical-binding: t; -*-
;;
;; Copyright (C) 2012 by Ric Lister
;;
;; Author: Ric Lister
;; Version: 0.1
;; Package-Requires: ((emacs "29.1") (org "9.6"))
;; URL: https://github.com/rlister/org-present
;;
;; This file is not part of GNU Emacs.
;;
;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.
;;
;;; Commentary:
;;
;; This is meant to be an extremely minimalist presentation tool for
;; Emacs org-mode.
;;
;; Usage:
;;
;; Add the following to your Emacs config:
;;
;;   (add-to-list 'load-path "~/path/to/org-present")
;;   (autoload 'org-present "org-present" nil t)
;;
;;   (add-hook 'org-present-mode-hook
;;             (lambda ()
;;               (when org-present-mode
;;                 (org-present-big)
;;                 (org-present-read-only))))
;;
;; Open an org-mode file with each slide under a top-level heading;
;; text before the first one is the title slide.  `org-present'
;; toggles the presentation.  PageDown/PageUp move forward and backward
;; through slides; while the buffer is read-only, right/left, SPC and
;; DEL do too.  C-c C-q quits.
;;
;; `org-present-mode-hook' runs, with the buffer widened, both when the
;; presentation starts and when it ends; check `org-present-mode' to
;; tell which.  Changes made with `org-present-big',
;; `org-present-read-only', `org-present-hide-cursor' and
;; `org-present-set-local' are undone when the presentation ends.
;;
;; This works well with hide-mode-line (http://webonastick.com/emacs-lisp/hide-mode-line.el),
;; which hides the mode-line when only one frame and buffer are open.

;;; Code:

(require 'org)
(require 'face-remap)

(defgroup org-present nil
  "Minimalist presentation minor mode for Org."
  :group 'org)

(defcustom org-present-text-scale 4
  "Text scale set by `org-present-big'."
  :type 'integer)

(defcustom org-present-hide-stars-in-headings t
  "Which stars of headings to hide during the presentation.
The value t hides all of them, `leading' all but the last one."
  :type '(choice (const :tag "None" nil)
                 (const :tag "All" t)
                 (const :tag "All but the last" leading)))

(defcustom org-present-startup-folded nil
  "Non-nil means fold each slide when navigating to it.
Like `org-startup-folded', but for presentation mode.  Also analogous
to introduction of slide items by effects in other presentation
programs: i.e., if you do not want to show the whole slide at first,
but to unfurl it slowly, set this to non-nil."
  :type 'boolean)

;;;###autoload
(defvar org-present-after-navigate-functions nil
  "Abnormal hook run after navigating to a new slide.
Each function is called with the name of the presentation buffer and
the slide's heading, or the document title on the title slide.")

(defvar-local org-present-one-big-page nil
  "Non-nil while all slides are shown at once.")

(defvar-local org-present--active nil
  "Non-nil while the buffer is set up for presenting.")

(defvar-local org-present--text-scale 0
  "Text scale of the buffer before the presentation started.")

(defvar-local org-present--restriction nil
  "Narrowing before the presentation started, as (BEG . END) markers.")

(defvar-local org-present--folds nil
  "Folded regions before the presentation started.
As returned by `org-fold-core-get-regions' with markers.")

(defconst org-present--slide-regexp "^\\* "
  "Regexp matching the heading of a slide.")

(defvar-local org-present--saved-locals nil
  "Variables set by `org-present-set-local', with their prior state.
Each element is (VARIABLE LOCALP . VALUE).")

(defun org-present--if-read-only (command)
  "Return COMMAND if the buffer is read-only.
As a `menu-item' filter, this makes a key change slides only while the
buffer is read-only and keeps its usual binding otherwise."
  (and buffer-read-only command))

(defvar-keymap org-present-mode-keymap
  :doc "Keymap for `org-present-mode'."
  "<next>"  #'org-present-next
  "<prior>" #'org-present-prev
  "<right>" '(menu-item "" org-present-next :filter org-present--if-read-only)
  "<left>"  '(menu-item "" org-present-prev :filter org-present--if-read-only)
  "SPC"     '(menu-item "" org-present-next :filter org-present--if-read-only)
  "DEL"     '(menu-item "" org-present-prev :filter org-present--if-read-only)
  "C-c C-=" #'org-present-big
  "C-c C--" #'org-present-small
  "C-c C-q" #'org-present-quit
  "C-c C-r" #'org-present-read-only
  "C-c C-w" #'org-present-read-write
  "C-c <"   #'org-present-beginning
  "C-c >"   #'org-present-end
  "C-c C-1" #'org-present-toggle-one-big-page)

;;;###autoload
(define-minor-mode org-present-mode
  "Minimalist presentation minor mode for Org mode.
Each top-level heading is a slide; text before the first one is
the title slide.  `org-present-mode-hook' runs with the buffer
widened, both when the presentation starts and when it ends."
  :lighter " OP"
  :keymap org-present-mode-keymap
  :after-hook (if org-present-mode
                  (progn
                    (org-present-narrow)
                    (org-present-run-after-navigate-functions))
                (org-present--restore-restriction))
  (if org-present-mode
      (progn
        (unless org-present--active
          (org-present--start))
        (widen))
    (when org-present--active
      (org-present--stop)))
  (setq org-present--active org-present-mode))

;;;###autoload
(defun org-present ()
  "Toggle the presentation of the current Org buffer."
  (interactive)
  (org-present-mode 'toggle))

(defun org-present-quit ()
  "Quit the presentation."
  (interactive)
  (org-present-mode -1))

(defun org-present--start ()
  "Set up the current buffer for presenting."
  (setq org-present--text-scale text-scale-mode-amount
        org-present--restriction (and (buffer-narrowed-p)
                                      (cons (copy-marker (point-min))
                                            (copy-marker (point-max) t))))
  (widen)
  (setq org-present--folds (org-fold-core-get-regions :with-markers t))
  (org-present-add-overlays)
  (unless org-hide-emphasis-markers
    (org-present-set-local 'org-hide-emphasis-markers t)
    (font-lock-flush))
  (add-hook 'change-major-mode-hook #'org-present-quit nil t))

(defun org-present--stop ()
  "Undo the set-up of `org-present--start' and `org-present-set-local'."
  (remove-hook 'change-major-mode-hook #'org-present-quit t)
  (widen)
  (org-present-rm-overlays)
  (org-fold-core-regions org-present--folds :override t :clean-markers t)
  (setq org-present--folds nil)
  (org-present-small)
  (dolist (variable (mapcar #'car org-present--saved-locals))
    (org-present--restore-local variable))
  (font-lock-flush))

(defun org-present--restore-restriction ()
  "Narrow the buffer as it was before the presentation started."
  (when org-present--restriction
    (let ((beg (car org-present--restriction))
          (end (cdr org-present--restriction)))
      (narrow-to-region beg end)
      (set-marker beg nil)
      (set-marker end nil))
    (setq org-present--restriction nil)))

(defun org-present-set-local (variable value)
  "Set VARIABLE to VALUE in this buffer until the presentation ends."
  (unless (assq variable org-present--saved-locals)
    (push (cons variable (cons (local-variable-p variable)
                               (and (boundp variable)
                                    (symbol-value variable))))
          org-present--saved-locals))
  (set (make-local-variable variable) value))

(defun org-present--restore-local (variable)
  "Restore VARIABLE to its value before `org-present-set-local' set it."
  (when-let* ((saved (assq variable org-present--saved-locals)))
    (if (cadr saved)
        (set (make-local-variable variable) (cddr saved))
      (kill-local-variable variable))
    (setq org-present--saved-locals (delq saved org-present--saved-locals))))

(defun org-present-top ()
  "Jump to the current slide's heading, or to the start of the title slide."
  (end-of-line)
  (unless (re-search-backward org-present--slide-regexp nil t)
    (goto-char (point-min))))

(defun org-present-next ()
  "Jump to next top-level heading."
  (interactive)
  (widen)
  (org-present-top)
  (end-of-line)
  (when (re-search-forward org-present--slide-regexp nil t)
    (goto-char (match-beginning 0)))
  (org-present-narrow)
  (org-present-run-after-navigate-functions))

(defun org-present-prev ()
  "Jump to previous top-level heading."
  (interactive)
  (widen)
  (org-present-top)
  (unless (bobp)
    (backward-char))
  (org-present-narrow)
  (org-present-run-after-navigate-functions))

(defun org-present-narrow ()
  "Show just the current slide.
In a slide, narrow to its top-level subtree, else show the title
slide (before the first top-level heading)."
  (setq org-present-one-big-page nil)
  (widen)
  (org-present-top)
  (if (looking-at-p org-present--slide-regexp)
      (progn
        (org-narrow-to-subtree)
        (org-fold-show-all '(headings)))
    (narrow-to-region (point-min)
                      (if (re-search-forward org-present--slide-regexp nil t)
                          (1- (match-beginning 0))
                        (point-max)))
    (goto-char (point-min))))

(defun org-present-beginning ()
  "Jump to first slide of presentation."
  (interactive)
  (widen)
  (goto-char (point-min))
  (org-present-narrow)
  (org-present-run-after-navigate-functions))

(defun org-present-end ()
  "Jump to last slide of presentation."
  (interactive)
  (widen)
  (goto-char (point-max))
  (org-present-narrow)
  (org-present-run-after-navigate-functions))

(defun org-present-slide-position ()
  "Return the current slide's position as (INDEX . TOTAL), counting from 1.
Text before the first top-level heading counts as the title slide."
  (org-with-wide-buffer
   (let ((here (point))
         (index 0)
         (total 0))
     (goto-char (point-min))
     (unless (looking-at-p org-present--slide-regexp)
       (setq index 1 total 1))
     (while (re-search-forward org-present--slide-regexp nil t)
       (setq total (1+ total))
       (when (<= (match-beginning 0) here)
         (setq index (1+ index))))
     (cons index total))))

(defun org-present-big ()
  "Make font size larger."
  (interactive)
  (text-scale-set org-present-text-scale))

(defun org-present-small ()
  "Change font size back to what it was before the presentation."
  (interactive)
  (text-scale-set org-present--text-scale))

(defun org-present-add-overlay (beginning end)
  "Hide the text from BEGINNING to END during the presentation."
  (let ((overlay (make-overlay beginning end)))
    (overlay-put overlay 'org-present t)
    ;; Org takes a heading whose stars are `invisible' for a folded one.
    (overlay-put overlay 'display "")))

(defun org-present-show-option (string)
  "Return non-nil if STRING is an exporter option whose value we show."
  (save-match-data
    (string-match
     (regexp-opt '("title:" "author:" "date:" "email:"))
     string)))

(defun org-present-add-overlays ()
  "Add overlays for this mode."
  (save-excursion
    ;; hide org-mode options starting with #+
    (goto-char (point-min))
    (while (re-search-forward "^[[:space:]]*\\(#\\+\\)\\([^[:space:]]+\\).*" nil t)
      (let ((end (if (org-present-show-option (match-string 2)) 2 0)))
        (org-present-add-overlay (match-beginning 1) (match-end end))))
    ;; hide stars in headings
    (when org-present-hide-stars-in-headings
      (goto-char (point-min))
      (while (re-search-forward
              (if (eq org-present-hide-stars-in-headings 'leading)
                  "^\\(\\*+\\)\\*"
                "^\\(\\*+\\)")
              nil t)
        (org-present-add-overlay (match-beginning 1) (match-end 1))))))

(defun org-present-rm-overlays ()
  "Remove overlays for this mode."
  (save-restriction
    (widen)
    (remove-overlays nil nil 'org-present t)))

(defun org-present-read-only ()
  "Make buffer read-only and hide the cursor."
  (interactive)
  (org-present-set-local 'buffer-read-only t)
  (org-present-hide-cursor))

(defun org-present-read-write ()
  "Make buffer read/write and show the cursor."
  (interactive)
  (org-present-set-local 'buffer-read-only nil)
  (org-present-show-cursor))

(defun org-present-hide-cursor ()
  "Hide the cursor in this buffer."
  (interactive)
  (org-present-set-local 'cursor-type nil))

(defun org-present-show-cursor ()
  "Show the cursor in this buffer as it was before it was hidden."
  (interactive)
  (org-present--restore-local 'cursor-type))

(defun org-present-toggle-one-big-page ()
  "Toggle showing all pages in a buffer."
  (interactive)
  (if org-present-one-big-page
      (progn
        (org-present-narrow)
        (org-present-run-after-navigate-functions))
    (widen)
    (setq org-present-one-big-page t)))

(defun org-present-run-after-navigate-functions ()
  "Fold the slide if `org-present-startup-folded' is non-nil.
Then run `org-present-after-navigate-functions' with the buffer name
and the slide's heading."
  (when org-present-startup-folded (org-cycle))
  (run-hook-with-args 'org-present-after-navigate-functions
                      (buffer-name)
                      (or (org-get-heading t t t t) (org-get-title) "")))

(provide 'org-present)
;;; org-present.el ends here
