# GPU ゼロの Flix 決定論マルチプレイサーバー用 Dockerfile
# ビルド（examples/netplay-demo/ をコンテキストにして実行）:
#   docker build -t netplay-demo-server examples/netplay-demo
# 事前準備:
#   make -C examples/netplay-demo build-server-jar
FROM eclipse-temurin:25-jre-jammy

WORKDIR /app
COPY server/artifact/server.jar /app/server.jar

ENV PORT=8080
ENV MAX_CONN=512
ENV TICK_HZ=20
EXPOSE 8080

HEALTHCHECK --interval=10s --timeout=3s --start-period=5s --retries=3 \
  CMD curl -fsS http://127.0.0.1:${PORT}/health || exit 1

ENTRYPOINT ["java", "-XX:+UseZGC", "-Xms64m", "-Xmx256m", "-jar", "/app/server.jar"]
