SHELL := /bin/bash

.PHONY: install start start-prod clean

install:
	npm install

start:
	npm start

start-prod:
	npm run start:prod

clean:
	rm -rf node_modules
