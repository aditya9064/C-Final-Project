// Each yard entry contains a primitive, its color and its world transform in cm.
// Both renderers consume the same triangles, including ramps and rotated cover.
const ring = Array.from({ length: 8 }, (_, i) => [
  0.5 * Math.cos((i * Math.PI) / 4),
  0.5 * Math.sin((i * Math.PI) / 4),
]);
const square = [
  [-0.5, -0.5],
  [0.5, -0.5],
  [0.5, 0.5],
  [-0.5, 0.5],
];

function solid(out, outline, tint, transform) {
  const bottom = outline.map(([x, z]) => transform(x, -0.5, z));
  const top = outline.map(([x, z]) => transform(x, 0.5, z));
  const rgb = [16, 8, 0].map((shift) => ((tint >> shift) & 255) / 255);
  function face(a, b, c) {
    const u = b.map((v, i) => v - a[i]),
      v = c.map((n, i) => n - a[i]);
    const nx = u[1] * v[2] - u[2] * v[1],
      ny = u[2] * v[0] - u[0] * v[2],
      nz = u[0] * v[1] - u[1] * v[0];
    const light =
      0.69 +
      0.31 *
        Math.max(
          0,
          (0.48 * nx + 0.78 * ny + 0.4 * nz) / (Math.hypot(nx, ny, nz) || 1),
        );
    for (const point of [a, b, c])
      out.push(...point, rgb[0] * light, rgb[1] * light, rgb[2] * light);
  }
  for (let i = 0; i < outline.length; i++) {
    const j = (i + 1) % outline.length;
    face(bottom[i], top[i], top[j]);
    face(bottom[i], top[j], bottom[j]);
    if (i > 0 && j !== 0) {
      face(top[0], top[j], top[i]);
      face(bottom[0], bottom[i], bottom[j]);
    }
  }
}

export function yardMesh(shapes) {
  const vertices = [];
  for (const [
    kind,
    color,
    x,
    y,
    z,
    ax,
    ay,
    az,
    bx,
    by,
    bz,
    cx,
    cy,
    cz,
  ] of shapes)
    solid(vertices, kind ? ring : square, parseInt(color, 16), (u, v, w) => [
      (x + ax * u + bx * v + cx * w) / 100,
      (y + ay * u + by * v + cy * w) / 100,
      (z + az * u + bz * v + cz * w) / 100,
    ]);
  return new Float32Array(vertices);
}

// Shared articulated soldier parts. Move them with each replicated pose.
function modelPart(x, y, z, w, h, d, color, leg = 0) {
  const data = [];
  solid(data, square, color, (u, v, s) => [x + u * w, y + v * h, z + s * d]);
  return { data, leg };
}
function soldier(color) {
  return [
    modelPart(-0.135, 0.36, 0, 0.22, 0.72, 0.26, 0x374243, -1),
    modelPart(0.135, 0.36, 0, 0.22, 0.72, 0.26, 0x374243, 1),
    modelPart(0, 0.99, 0, 0.48, 0.61, 0.34, color),
    modelPart(0, 1.5, 0, 0.32, 0.32, 0.3, 0xb79578),
    modelPart(0, 1.67, 0, 0.38, 0.16, 0.35, color),
    modelPart(0, 1.52, -0.153, 0.27, 0.085, 0.035, 0x28363a),
    modelPart(-0.27, 1.12, -0.09, 0.15, 0.29, 0.27, color),
    modelPart(0.27, 1.12, -0.09, 0.15, 0.29, 0.27, color),
    modelPart(0.18, 1.16, -0.32, 0.12, 0.14, 0.62, 0x303a3a),
  ];
}
const soldiers = [soldier(0x329e9b), soldier(0xe38540)];
const grenade = modelPart(0, 0, 0, 0.2, 0.2, 0.2, 0x5d6935);
export function actorMesh(frame, previous, seat, blend, walk) {
  const vertices = [];
  frame.players.forEach((p, i) => {
    if (i === seat - 1 || p[5] <= 0) return;
    const a = previous?.players[i] || p;
    const smooth = a[5] > 0 && Math.hypot(a[0] - p[0], a[2] - p[2]) < 700;
    const t = smooth ? blend : 1;
    const x = (a[0] + (p[0] - a[0]) * t) / 100,
      y = (a[1] + (p[1] - a[1]) * t) / 100,
      z = (a[2] + (p[2] - a[2]) * t) / 100;
    const c = Math.cos(p[3] / 1000),
      s = Math.sin(p[3] / 1000),
      height = p[8] & 1 ? 0.62 : 1;
    const stride =
      smooth && (a[0] !== p[0] || a[2] !== p[2])
        ? 0.15 * Math.sin(walk + i)
        : 0;
    for (const { data, leg } of soldiers[i < 10 ? 0 : 1]) {
      for (let j = 0; j < data.length; j += 6) {
        const dx = data[j],
          dz = data[j + 2] + leg * stride;
        vertices.push(
          x + c * dx - s * dz,
          y + data[j + 1] * height,
          z + s * dx + c * dz,
          data[j + 3],
          data[j + 4],
          data[j + 5],
        );
      }
    }
  });
  for (const [, x, y, z] of frame.grenades) {
    for (let j = 0; j < grenade.data.length; j += 6) {
      const d = grenade.data;
      vertices.push(
        x / 100 + d[j],
        y / 100 + d[j + 1],
        z / 100 + d[j + 2],
        d[j + 3],
        d[j + 4],
        d[j + 5],
      );
    }
  }
  return new Float32Array(vertices);
}

function webGLRenderer(gl, world) {
  const program = gl.createProgram();
  for (const [type, source] of [
    [
      gl.VERTEX_SHADER,
      `
    attribute vec3 point, tint;
    uniform vec3 eye;
    uniform vec4 turn;
    uniform vec2 lens;
    varying lowp vec3 color;
    void main(){
      vec3 d=point-eye;
      float forward=turn.y*d.x-turn.x*d.z;
      float depth=turn.w*d.y+turn.z*forward;
      gl_Position=vec4((turn.x*d.x+turn.y*d.z)*lens.x,
        (turn.z*d.y-turn.w*forward)*lens.y,depth*1.0008-.12,depth);
      color=tint;
    }`,
    ],
    [
      gl.FRAGMENT_SHADER,
      `precision mediump float;
      varying lowp vec3 color; void main(){gl_FragColor=vec4(color,1.0);}`,
    ],
  ]) {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    gl.attachShader(program, shader);
  }
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS))
    throw Error(gl.getProgramInfoLog(program));
  gl.useProgram(program);
  const uniforms = Object.fromEntries(
    ["eye", "turn", "lens"].map((k) => [k, gl.getUniformLocation(program, k)]),
  );
  const point = gl.getAttribLocation(program, "point"),
    tint = gl.getAttribLocation(program, "tint");
  const yard = gl.createBuffer(),
    actors = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, yard);
  gl.bufferData(gl.ARRAY_BUFFER, world, gl.STATIC_DRAW);
  gl.enableVertexAttribArray(point);
  gl.enableVertexAttribArray(tint);
  gl.enable(gl.DEPTH_TEST);
  gl.enable(gl.CULL_FACE);
  gl.clearColor(0.65, 0.75, 0.79, 1);
  function draw(buffer, count) {
    gl.bindBuffer(gl.ARRAY_BUFFER, buffer);
    gl.vertexAttribPointer(point, 3, gl.FLOAT, false, 24, 0);
    gl.vertexAttribPointer(tint, 3, gl.FLOAT, false, 24, 12);
    gl.drawArrays(gl.TRIANGLES, 0, count / 6);
  }
  return (eye, yaw, pitch, fov, dynamic, gun) => {
    const lens = 1 / Math.tan(fov / 2);
    gl.viewport(0, 0, gl.canvas.width, gl.canvas.height);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.uniform3fv(uniforms.eye, eye);
    gl.uniform4f(
      uniforms.turn,
      Math.cos(yaw),
      Math.sin(yaw),
      Math.cos(pitch),
      Math.sin(pitch),
    );
    gl.uniform2f(
      uniforms.lens,
      (lens * gl.canvas.height) / gl.canvas.width,
      lens,
    );
    draw(yard, world.length);
    gl.bindBuffer(gl.ARRAY_BUFFER, actors);
    gl.bufferData(gl.ARRAY_BUFFER, dynamic, gl.DYNAMIC_DRAW);
    draw(actors, dynamic.length);
    if (gun) {
      gl.clear(gl.DEPTH_BUFFER_BIT);
      gl.bindBuffer(gl.ARRAY_BUFFER, actors);
      gl.bufferData(gl.ARRAY_BUFFER, gun, gl.DYNAMIC_DRAW);
      draw(actors, gun.length);
    }
  };
}

// A small depth buffer keeps players behind cover even when the browser disables WebGL.
function softwareRenderer(canvas, world) {
  const ctx = canvas.getContext("2d", { alpha: false });
  let image, pixels, depth;
  return (eye, yaw, pitch, fov, dynamic, gun) => {
    const w = canvas.width,
      h = canvas.height,
      lens = h / (2 * Math.tan(fov / 2));
    if (image?.width !== w || image.height !== h) {
      image = ctx.createImageData(w, h);
      pixels = new Uint32Array(image.data.buffer);
      depth = new Float32Array(w * h);
    }
    pixels.fill(0xffc9bfa6);
    depth.fill(0);
    const cy = Math.cos(yaw),
      sy = Math.sin(yaw),
      cp = Math.cos(pitch),
      sp = Math.sin(pitch);
    function triangle(a, b, c, color) {
      const project = (p) => [
        w / 2 + (lens * p[0]) / p[2],
        h / 2 - (lens * p[1]) / p[2],
        1 / p[2],
      ];
      const [p, q, r] = [project(a), project(b), project(c)];
      const ax = q[0] - p[0],
        ay = q[1] - p[1],
        bx = r[0] - p[0],
        by = r[1] - p[1],
        area = ax * by - ay * bx;
      if (area >= -0.0001) return;
      const x0 = Math.max(0, Math.ceil(Math.min(p[0], q[0], r[0]))),
        x1 = Math.min(w - 1, Math.floor(Math.max(p[0], q[0], r[0])));
      const y0 = Math.max(0, Math.ceil(Math.min(p[1], q[1], r[1]))),
        y1 = Math.min(h - 1, Math.floor(Math.max(p[1], q[1], r[1])));
      for (let y = y0; y <= y1; y++) {
        let u = ((x0 - p[0]) * by - (y - p[1]) * bx) / area,
          v = (ax * (y - p[1]) - ay * (x0 - p[0])) / area;
        for (let x = x0; x <= x1; x++, u += by / area, v -= ay / area) {
          if (u < 0 || v < 0 || u + v > 1) continue;
          const z = p[2] + u * (q[2] - p[2]) + v * (r[2] - p[2]),
            i = y * w + x;
          if (z > depth[i]) {
            depth[i] = z;
            pixels[i] = color;
          }
        }
      }
    }
    for (const mesh of [world, dynamic, gun]) {
      if (!mesh) continue;
      if (mesh === gun) depth.fill(0);
      for (let i = 0; i < mesh.length; i += 18) {
        const points = [];
        for (let j = i; j < i + 18; j += 6) {
          const dx = mesh[j] - eye[0],
            dy = mesh[j + 1] - eye[1],
            dz = mesh[j + 2] - eye[2],
            f = sy * dx - cy * dz;
          points.push([cy * dx + sy * dz, cp * dy - sp * f, sp * dy + cp * f]);
        }
        if (points.every((p) => p[2] < 0.06)) continue;
        let polygon = points;
        if (points.some((p) => p[2] < 0.06)) {
          polygon = [];
          for (let j = 0; j < 3; j++) {
            const a = points[j],
              b = points[(j + 1) % 3];
            if (a[2] >= 0.06) polygon.push(a);
            if (a[2] >= 0.06 !== b[2] >= 0.06) {
              const t = (0.06 - a[2]) / (b[2] - a[2]);
              polygon.push([
                a[0] + (b[0] - a[0]) * t,
                a[1] + (b[1] - a[1]) * t,
                0.06,
              ]);
            }
          }
        }
        const color =
          0xff000000 |
          (Math.round(mesh[i + 5] * 255) << 16) |
          (Math.round(mesh[i + 4] * 255) << 8) |
          Math.round(mesh[i + 3] * 255);
        for (let j = 1; j < polygon.length - 1; j++)
          triangle(polygon[0], polygon[j], polygon[j + 1], color);
      }
    }
    ctx.putImageData(image, 0, 0);
  };
}

export function makeRenderer(canvas, world) {
  const gl = canvas.getContext("webgl", {
    antialias: false,
    alpha: false,
    powerPreference: "low-power",
  });
  return {
    draw: gl ? webGLRenderer(gl, world) : softwareRenderer(canvas, world),
    maxHeight: gl ? 540 : 240,
  };
}

const weaponParts = [
  modelPart(0.01, -0.035, 0.145, 0.085, 0.095, 0.21, 0x434b47),
  modelPart(0, 0, 0, 0.078, 0.082, 0.25, 0x414a4b),
  modelPart(0, 0.051, -0.015, 0.063, 0.023, 0.17, 0x242e30),
  modelPart(0, 0.064, -0.085, 0.033, 0.045, 0.018, 0x343c3c),
  modelPart(0, -0.018, -0.19, 0.06, 0.065, 0.17, 0x59615a),
  modelPart(0, 0, -0.34, 0.029, 0.028, 0.18, 0x343c3c),
  modelPart(0, 0.038, -0.29, 0.017, 0.05, 0.014, 0x343c3c),
  modelPart(0, -0.08, -0.045, 0.05, 0.098, 0.071, 0x333c3e),
  modelPart(0.035, -0.09, 0.065, 0.087, 0.09, 0.14, 0x64624b),
  modelPart(-0.04, -0.06, -0.15, 0.092, 0.075, 0.095, 0x746e53),
];
export function rifleMesh(eye, yaw, pitch, aiming, kick) {
  const out = [],
    cy = Math.cos(yaw),
    sy = Math.sin(yaw),
    cp = Math.cos(pitch),
    sp = Math.sin(pitch);
  for (const { data } of weaponParts) {
    for (let i = 0; i < data.length; i += 6) {
      const x = data[i] + (aiming ? 0 : 0.16),
        y = data[i + 1] - (aiming ? 0.067 : 0.145) + kick * 0.014;
      const forward = -data[i + 2] + 0.39 - kick * 0.045,
        horizontal = forward * cp - y * sp;
      out.push(
        eye[0] + x * cy + horizontal * sy,
        eye[1] + y * cp + forward * sp,
        eye[2] + x * sy - horizontal * cy,
        data[i + 3],
        data[i + 4],
        data[i + 5],
      );
    }
  }
  return new Float32Array(out);
}
