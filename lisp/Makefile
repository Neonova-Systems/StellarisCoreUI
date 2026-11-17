SBCL ?= sbcl

.PHONY: test check

test:
	$(SBCL) --non-interactive --load tests/run-tests.lisp

check:
	sh tests/check.sh
