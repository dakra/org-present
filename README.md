# org-present-mode
[![NonGNU ELPA](https://elpa.nongnu.org/nongnu/org-present.svg)](https://elpa.nongnu.org/nongnu/org-present.html)

This is meant to be an extremely minimalist presentation tool for
Emacs [org-mode](http://orgmode.org/).  Simply layout your
presentation with each slide under a top-level header, toggle the
presentation with `org-present`, and page through the slides with
PageDown/PageUp (or left/right while the buffer is read-only).

## Philosophy

Most of the time I'm giving a talk, it is a work in progress and I want to be be able to edit
as I go along. Also, to split my frame and work on code examples with my slides still visible.

## Configuration

Add something like this to your emacs config:

```lisp
(add-to-list 'load-path "~/path/to/org-present")
(autoload 'org-present "org-present" nil t)
```

`org-present-mode-hook` runs, with the buffer widened, both when the
presentation starts and when it ends; check `org-present-mode` to tell
which.  The following will enlarge text, show images (Org 9.8 or
later), hide the cursor and make the buffer read-only:

```lisp
(with-eval-after-load 'org-present
  (add-hook 'org-present-mode-hook
            (lambda ()
              (if org-present-mode
                  (progn
                    (org-present-big)
                    (org-present-read-only)
                    (org-link-preview-region))
                (org-link-preview-clear)))))
```

Text size, read-only state and cursor, and variables set with
`org-present-set-local`, are restored when the presentation ends.

Then toggle the presentation with:

```
M-x org-present
```

Keys are:
- PageDown/PageUp for movement
- left/right, SPC and DEL for movement while the buffer is read-only
- C-c C-= for large txt
- C-c C-- for small text
- C-c C-q for quit (which will return you back to vanilla org-mode)
- C-c < and C-c > to jump to first/last slide
- C-c C-r for buffer read-only, hiding the cursor
- C-c C-w for buffer read/write, showing the cursor
- C-c C-1 for one big page showing all slides

`org-present-after-navigate-functions` is called with the buffer name
and the slide's heading after each move; `org-present-slide-position`
returns the current slide number and the number of slides.

## Beautification

This works well with
[hide-mode-line](http://webonastick.com/emacs-lisp/hide-mode-line.el),
which hides the mode-line when only one frame and buffer are open.

If you're on a Mac with an older emacs you might also want to look at the
[fullscreen patch](http://cloud.github.com/downloads/typester/emacs/feature-fullscreen.patch).
`toggle-frame-fullscreen` comes with emacs 24.

## Customization

David Wilson from System Crafters has made an excellent [blog post](https://systemcrafters.net/emacs-tips/presentations-with-org-present/) and [video](https://www.youtube.com/watch?v=SCPoF1PTZpI) about customization of `org-present`.

## Copyright

Copyright © 2014 Richard Lister.
