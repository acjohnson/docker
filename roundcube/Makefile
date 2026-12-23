FULLTAG=registry.thejohnsons.site/debianbased:roundcube
DOCKERFILE=Dockerfile
PLUGIN_REPO=https://github.com/acjohnson/roundcube-ai-inbox-plugin.git
BUILD_HASH=$(shell git ls-remote $(PLUGIN_REPO) refs/heads/master 2>/dev/null | cut -c1-8)
all: build

build:
	docker build --build-arg BUILD_HASH=$(BUILD_HASH) -t $(FULLTAG) -f $(DOCKERFILE) .

rebuild:
	docker build --no-cache --build-arg BUILD_HASH=$(BUILD_HASH) -t $(FULLTAG) -f $(DOCKERFILE) .

push: build
	docker push $(FULLTAG)
