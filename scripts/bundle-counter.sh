#!/bin/sh
exec bun build src/counter.ts --target=browser --format=iife --conditions=production --minify "$@"
