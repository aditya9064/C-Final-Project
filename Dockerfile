FROM node:22-bookworm AS build
RUN apt-get update && apt-get install -y --no-install-recommends cmake g++ make git python3 unzip curl libfontconfig1 libx11-6 libxcursor1 libxinerama1 libxi6 libxrandr2 libgl1 libasound2
WORKDIR /app
COPY . .
RUN cmake -S . -B /tmp/build -DCMAKE_BUILD_TYPE=Release && cmake --build /tmp/build --target fireteam_godot -j2
ARG RELEASE=https://github.com/godotengine/godot/releases/download/4.7-stable
RUN curl -fL "$RELEASE/Godot_v4.7-stable_linux.x86_64.zip" -o /tmp/engine.zip && unzip -p /tmp/engine.zip Godot_v4.7-stable_linux.x86_64 > /usr/local/bin/godot && chmod +x /usr/local/bin/godot
RUN mkdir -p /root/.local/share/godot/export_templates/4.7.stable build-web && curl -fL "$RELEASE/Godot_v4.7-stable_export_templates.tpz" -o /tmp/templates.zip && unzip -j /tmp/templates.zip 'templates/web*.zip' -d /root/.local/share/godot/export_templates/4.7.stable && find godot -name '*.import' -exec sed -i 's/^process\/size_limit=0$/process\/size_limit=1024/' {} + && godot --headless --path godot --import && godot --headless --path godot --export-release Web ../build-web/index.html && gzip -k build-web/index.wasm build-web/index.pck build-web/index.js
FROM node:22-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends libfontconfig1 libx11-6 libxcursor1 libxinerama1 libxi6 libxrandr2 libgl1 libasound2 && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY --from=build /usr/local/bin/godot /usr/local/bin/godot
COPY --from=build /app/godot godot
COPY --from=build /app/build-web build-web
COPY web web
ENV FIRETEAM_BIND_HOST=0.0.0.0
CMD ["bash","-c","godot --headless --path godot res://scenes/web_host.tscn & node web/serve.mjs & wait -n"]
