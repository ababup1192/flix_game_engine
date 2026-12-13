# examples/netplay-demo/Makefile — ローカル開発用の engine_full 同期・プラグイン同期・テスト・ビルド補助

ENGINE_ROOT := ../..
ENGINE_FULL := $(ENGINE_ROOT)/build/fpkg-store/current/engine_full

.PHONY: sync-lib sync-plugins test-client test-server test build-server-jar run-server run-client export-web

sync-lib:
	@if [ ! -f "$(ENGINE_FULL)/flix.toml" ]; then \
		echo "engine_full が build/fpkg-store/current/engine_full にありません。リポジトリ根で make sync-engine-full を実行してください"; exit 1; \
	fi; \
	ver=$$(sed -n 's/^version[[:space:]]*=[[:space:]]*"\([^"]*\)".*/\1/p' "$(ENGINE_FULL)/flix.toml" | head -n 1); \
	if [ -z "$$ver" ]; then echo "engine_full/flix.toml から version を取得できません"; exit 1; fi; \
	for sub in client server; do \
		if [ -d "$$sub" ]; then \
			mkdir -p "$$sub/lib/github/ababup1192/flix_game_engine/$$ver"; \
			cp -f "$(ENGINE_FULL)/flix.toml" "$$sub/lib/github/ababup1192/flix_game_engine/$$ver/flix_game_engine-$$ver.toml"; \
			cp -f "$(ENGINE_FULL)/package.fpkg" "$$sub/lib/github/ababup1192/flix_game_engine/$$ver/flix_game_engine-$$ver.fpkg"; \
			rm -f "$$sub/packages.lock"; \
			if [ -e "$(CURDIR)/$(ENGINE_ROOT)/lib/cache" ]; then ln -sfn "$(CURDIR)/$(ENGINE_ROOT)/lib/cache" "$$sub/lib/cache"; fi; \
			if [ -e "$(CURDIR)/$(ENGINE_ROOT)/lib/external" ]; then ln -sfn "$(CURDIR)/$(ENGINE_ROOT)/lib/external" "$$sub/lib/external"; fi; \
		fi; \
	done; \
	echo "[netplay-demo] synced engine_full (v$$ver)"

sync-plugins:
	cd client && $(CURDIR)/$(ENGINE_ROOT)/bin/fge plugin add netplay-core --force
	cd server && $(CURDIR)/$(ENGINE_ROOT)/bin/fge plugin add netplay-server --force

test-client:
	cd client && $(CURDIR)/$(ENGINE_ROOT)/bin/flix test

test-server:
	cd server && $(CURDIR)/$(ENGINE_ROOT)/bin/flix test

test: test-client test-server

build-server-jar:
	cd server && $(CURDIR)/$(ENGINE_ROOT)/bin/flix build-jar

run-server: build-server-jar
	java -XX:+UseZGC -Xms64m -Xmx256m -jar server/artifact/server.jar

run-client:
	cd client && $(CURDIR)/$(ENGINE_ROOT)/bin/flix run

export-web:
	$(ENGINE_ROOT)/bin/fge export-web client --draft --no-browser-check
