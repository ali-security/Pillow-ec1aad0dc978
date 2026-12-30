#!/bin/bash

set -e
# removed fail fast flag -x; -rs lists every skipped test with its reason
python -m pytest -v -rs -W always --cov PIL --cov Tests --cov-report term Tests
