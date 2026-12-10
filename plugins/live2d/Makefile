# Live2D plugin build (completely isolated from engine_full / GL_JAR --release 17)
JDK_BIN := $(shell if [ -x ../../.devbox/nix/profile/default/bin/javac ]; then echo ../../.devbox/nix/profile/default/bin; else dirname $$(which javac); fi)
JAVAC := $(JDK_BIN)/javac
JAVA  := $(JDK_BIN)/java
JAR   := $(JDK_BIN)/jar

BUILD_DIR  := build
BRIDGE_JAR := $(BUILD_DIR)/fge-live2d-bridge.jar
FFM_JAR    := $(BUILD_DIR)/fge-live2d-ffm.jar

.PHONY: jars clean smoke

jars: $(BRIDGE_JAR) $(FFM_JAR)

$(BRIDGE_JAR): $(wildcard java_bridge/src/fge/live2d/*.java)
	@mkdir -p $(BUILD_DIR)/bridge_classes
	$(JAVAC) --release 17 -d $(BUILD_DIR)/bridge_classes java_bridge/src/fge/live2d/*.java
	$(JAR) cf $@ -C $(BUILD_DIR)/bridge_classes .

$(FFM_JAR): $(BRIDGE_JAR) $(wildcard java_ffm/src/fge/live2d/ffm/*.java)
	@mkdir -p $(BUILD_DIR)/ffm_classes
	$(JAVAC) --release 22 -cp $(BRIDGE_JAR) -d $(BUILD_DIR)/ffm_classes java_ffm/src/fge/live2d/ffm/*.java
	$(JAR) cf $@ -C $(BUILD_DIR)/ffm_classes .

clean:
	rm -rf $(BUILD_DIR)
