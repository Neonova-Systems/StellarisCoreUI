#!/bin/sh
# check.sh --- compile every lisp/*.lisp with warnings escalated to errors.
#
# Each file runs in its own SBCL process, so a failure in one file cannot
# leak state into the next. Output fasls go to a temp directory; nothing is
# written into the repository. The target reports every file and exits
# non-zero when any of them failed.

set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
REPO=$(cd "$ROOT/.." && pwd)
SBCL=${SBCL:-sbcl}
OUT=${TMPDIR:-/tmp/opencode}/ags-check
mkdir -p "$OUT"

QUICKLISP='(load (merge-pathnames "quicklisp/setup.lisp" (user-homedir-pathname)))'
KIT="(load \"$REPO/domain-specific-language-lisp/load.lisp\")"

export DSL_KIT_LOAD="$REPO/domain-specific-language-lisp/load.lisp"

failed=0
checked=0

check() {
    label=$1
    target=$2
    shift 2
    echo "check: $label"
    if CHECK_TARGET=$target \
       CHECK_OUTPUT="$OUT/$(basename "$target" .lisp).fasl" \
           "$SBCL" --non-interactive \
               --eval "$QUICKLISP" \
               --eval '(ql:quickload (list :cl-gobject-introspection :uiop) :silent t)' \
               --eval "$KIT" \
               --eval '(use-package :dsl-kit)' \
               "$@" \
               --load "$ROOT/tests/check-file.lisp"
    then
        echo "ok: $label"
        return 0
    else
        echo "FAILED: $label"
        return 1
    fi
}

for target in "$ROOT"/*.lisp; do
    label=$(basename "$target")
    checked=$((checked + 1))
    # Every file carries its own (load ...) chain except layer.lisp, which a
    # window file loads after state.lisp and card-kit.lisp. Give the check the
    # same dependencies here rather than teaching the source file about the
    # gate.
    case "$label" in
        layer.lisp)
            check "$label" "$target" \
                --eval "(load \"$ROOT/state.lisp\")" \
                --eval "(load \"$ROOT/card-kit.lisp\")" \
                || failed=$((failed + 1))
            ;;
        *)
            check "$label" "$target" || failed=$((failed + 1))
            ;;
    esac
done

echo "check: $checked files, $failed failed"
[ "$failed" -eq 0 ]
