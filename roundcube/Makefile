FULLTAG=registry.thejohnsons.site/debianbased:roundcube
DOCKERFILE=Dockerfile
PLUGIN_DIR=../roundcube-ai-inbox-plugin
BUILD_HASH=$(shell git -C $(PLUGIN_DIR) rev-parse --short=8 HEAD 2>/dev/null || echo "")
all: build

build:
	docker build --build-arg BUILD_HASH=$(BUILD_HASH) -t $(FULLTAG) -f $(DOCKERFILE) .

rebuild:
	docker build --no-cache --build-arg BUILD_HASH=$(BUILD_HASH) -t $(FULLTAG) -f $(DOCKERFILE) .

push: build
	docker push $(FULLTAG)
