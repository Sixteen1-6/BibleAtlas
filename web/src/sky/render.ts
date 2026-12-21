// WebGL2 drawing for the sky page: every verse as a point of light, and the
// lit links as lines. Light is added up (additive blending), as on the main
// map, so crowded places glow rather than turning into a flat blob.

/** Everything drawn as a point: verses first, then names. */
export interface Points {
  n: number;
  pos: Float32Array;
  color: Float32Array;
  size: Float32Array;
  /** 1 for a name (drawn with a ring), 0 for a verse. */
  ring: Float32Array;
}

export interface Camera {
  /** Point the camera turns around. */
  target: [number, number, number];
  /** Turn around the vertical axis, radians. */
  yaw: number;
  /** Tilt above the disc, radians. */
  pitch: number;
  /** Distance from the target. */
  dist: number;
}

const STAR_VS = `#version 300 es
in vec3 a_pos;
in vec3 a_color;
in float a_size;
in float a_lit;
in float a_vis;
in float a_ring;
uniform mat4 u_mvp;
uniform float u_scale;
uniform float u_focus;
out vec3 v_color;
out float v_alpha;
out float v_ring;
void main() {
  v_ring = a_ring;
  if (a_vis < 0.5) {
    gl_Position = vec4(2.0, 2.0, 2.0, 1.0);
    gl_PointSize = 0.0;
    v_color = vec3(0.0);
    v_alpha = 0.0;
    return;
  }
  vec4 p = u_mvp * vec4(a_pos, 1.0);
  gl_Position = p;
  float near = clamp(1.6 / max(p.w, 0.05), 0.25, 3.5);
  float lit = mix(1.0, a_lit, u_focus);
  gl_PointSize = clamp(a_size * u_scale * near * mix(1.0, 1.0 + 0.6 * a_lit, u_focus), 1.0, 64.0);
  v_color = mix(a_color, vec3(1.0, 0.86, 0.55), u_focus * a_lit * 0.35);
  v_alpha = mix(0.12, 1.0, lit) * clamp(near, 0.35, 1.0);
}`;

const STAR_FS = `#version 300 es
precision mediump float;
in vec3 v_color;
in float v_alpha;
in float v_ring;
out vec4 o;
void main() {
  vec2 d = gl_PointCoord * 2.0 - 1.0;
  float r2 = dot(d, d);
  if (r2 > 1.0) discard;
  float core = exp(-r2 * 9.0);
  float halo = exp(-r2 * 3.0) * 0.3 * (1.0 - r2);
  // A name (person, place, theme) wears a thin ring, so it never reads as a verse.
  float r = sqrt(r2);
  float ring = v_ring * exp(-pow((r - 0.78) * 9.0, 2.0)) * 0.9;
  vec3 c = v_color * (core + halo + ring) * v_alpha;
  // Premultiplied light over the page's own sky: no dark disc around a dim star.
  o = vec4(c, max(c.r, max(c.g, c.b)));
}`;

const LINE_VS = `#version 300 es
in vec3 a_pos;
in vec4 a_color;
uniform mat4 u_mvp;
out vec4 v_color;
void main() {
  gl_Position = u_mvp * vec4(a_pos, 1.0);
  v_color = a_color;
}`;

const LINE_FS = `#version 300 es
precision mediump float;
in vec4 v_color;
out vec4 o;
void main() {
  vec3 c = v_color.rgb * v_color.a;
  o = vec4(c, max(c.r, max(c.g, c.b)));
}`;

function compile(gl: WebGL2RenderingContext, vs: string, fs: string): WebGLProgram {
  const p = gl.createProgram()!;
  for (const [type, src] of [
    [gl.VERTEX_SHADER, vs],
    [gl.FRAGMENT_SHADER, fs],
  ] as const) {
    const s = gl.createShader(type)!;
    gl.shaderSource(s, src);
    gl.compileShader(s);
    if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s) ?? 'shader');
    gl.attachShader(p, s);
  }
  gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS)) throw new Error(gl.getProgramInfoLog(p) ?? 'link');
  return p;
}

/** Column-major view-projection matrix for a camera. */
/** shiftX, shiftY: where the target sits, in clip units from the centre, so a
 *  card over part of the screen never hides the thing it is about. */
export function viewProjection(c: Camera, aspect: number, shiftX = 0, shiftY = 0): Float32Array {
  const cp = Math.cos(c.pitch);
  const eye = [
    c.target[0] + c.dist * cp * Math.sin(c.yaw),
    c.target[1] + c.dist * Math.sin(c.pitch),
    c.target[2] + c.dist * cp * Math.cos(c.yaw),
  ];
  // Look-at.
  let fx = c.target[0] - eye[0];
  let fy = c.target[1] - eye[1];
  let fz = c.target[2] - eye[2];
  const fl = Math.hypot(fx, fy, fz) || 1;
  fx /= fl;
  fy /= fl;
  fz /= fl;
  // side = f x up(0,1,0)
  let sx = -fz;
  let sz = fx;
  const sl = Math.hypot(sx, sz) || 1;
  sx /= sl;
  sz /= sl;
  const sy = 0;
  // up = side x f
  const ux = sy * fz - sz * fy;
  const uy = sz * fx - sx * fz;
  const uz = sx * fy - sy * fx;
  const view = [
    sx, ux, -fx, 0,
    sy, uy, -fy, 0,
    sz, uz, -fz, 0,
    -(sx * eye[0] + sy * eye[1] + sz * eye[2]),
    -(ux * eye[0] + uy * eye[1] + uz * eye[2]),
    fx * eye[0] + fy * eye[1] + fz * eye[2],
    1,
  ];
  const fov = 50 * (Math.PI / 180);
  const f = 1 / Math.tan(fov / 2);
  const near = 0.005;
  const far = 20;
  const proj = [f / aspect, 0, 0, 0, 0, f, 0, 0, -shiftX, -shiftY, (far + near) / (near - far), -1, 0, 0, (2 * far * near) / (near - far), 0];
  const out = new Float32Array(16);
  for (let col = 0; col < 4; col++)
    for (let row = 0; row < 4; row++) {
      let s = 0;
      for (let k = 0; k < 4; k++) s += proj[k * 4 + row] * view[col * 4 + k];
      out[col * 4 + row] = s;
    }
  return out;
}

/** Screen position (CSS pixels) and depth of a point, or null behind the camera. */
export function project(m: Float32Array, x: number, y: number, z: number, w: number, h: number): [number, number, number] | null {
  const cw = m[3] * x + m[7] * y + m[11] * z + m[15];
  if (cw <= 0.001) return null;
  const cx = (m[0] * x + m[4] * y + m[8] * z + m[12]) / cw;
  const cy = (m[1] * x + m[5] * y + m[9] * z + m[13]) / cw;
  return [((cx + 1) / 2) * w, ((1 - cy) / 2) * h, cw];
}

export class SkyRenderer {
  readonly gl: WebGL2RenderingContext;
  private star: WebGLProgram;
  private line: WebGLProgram;
  private starVao: WebGLVertexArrayObject;
  private lineVao: WebGLVertexArrayObject;
  private litBuf: WebGLBuffer;
  private lineBuf: WebGLBuffer;
  private lineCount = 0;
  private n: number;
  focus = false;

  private visBuf: WebGLBuffer;
  private sparkVao: WebGLVertexArrayObject;
  private sparkPos: WebGLBuffer;
  private sparkCount = 0;

  constructor(
    readonly canvas: HTMLCanvasElement,
    stars: Points,
  ) {
    const gl = canvas.getContext('webgl2', { antialias: true, premultipliedAlpha: true });
    if (!gl) throw new Error('This browser cannot draw the sky (no WebGL2).');
    this.gl = gl;
    this.n = stars.n;
    this.star = compile(gl, STAR_VS, STAR_FS);
    this.line = compile(gl, LINE_VS, LINE_FS);

    this.starVao = gl.createVertexArray()!;
    gl.bindVertexArray(this.starVao);
    const attr = (prog: WebGLProgram, name: string, data: Float32Array, size: number, usage: number = gl.STATIC_DRAW) => {
      const buf = gl.createBuffer()!;
      gl.bindBuffer(gl.ARRAY_BUFFER, buf);
      gl.bufferData(gl.ARRAY_BUFFER, data, usage);
      const loc = gl.getAttribLocation(prog, name);
      gl.enableVertexAttribArray(loc);
      gl.vertexAttribPointer(loc, size, gl.FLOAT, false, 0, 0);
      return buf;
    };
    attr(this.star, 'a_pos', stars.pos, 3);
    attr(this.star, 'a_color', stars.color, 3);
    attr(this.star, 'a_size', stars.size, 1);
    attr(this.star, 'a_ring', stars.ring, 1);
    this.litBuf = attr(this.star, 'a_lit', new Float32Array(stars.n), 1, gl.DYNAMIC_DRAW);
    this.visBuf = attr(this.star, 'a_vis', new Float32Array(stars.n).fill(1), 1, gl.DYNAMIC_DRAW);

    // Sparks: a few bright points that run along a chain of links.
    this.sparkVao = gl.createVertexArray()!;
    gl.bindVertexArray(this.sparkVao);
    const SPARKS = 12;
    this.sparkPos = attr(this.star, 'a_pos', new Float32Array(SPARKS * 3), 3, gl.DYNAMIC_DRAW);
    attr(this.star, 'a_color', new Float32Array(SPARKS * 3).fill(1).map((_, i) => (i % 3 === 2 ? 0.75 : 1)), 3);
    attr(this.star, 'a_size', Float32Array.from({ length: SPARKS }, (_, i) => 9 * Math.pow(0.8, i)), 1);
    attr(this.star, 'a_ring', new Float32Array(SPARKS), 1);
    attr(this.star, 'a_lit', new Float32Array(SPARKS).fill(1), 1);
    attr(this.star, 'a_vis', new Float32Array(SPARKS).fill(1), 1);

    this.lineVao = gl.createVertexArray()!;
    gl.bindVertexArray(this.lineVao);
    this.lineBuf = gl.createBuffer()!;
    gl.bindBuffer(gl.ARRAY_BUFFER, this.lineBuf);
    const lp = gl.getAttribLocation(this.line, 'a_pos');
    const lc = gl.getAttribLocation(this.line, 'a_color');
    gl.enableVertexAttribArray(lp);
    gl.vertexAttribPointer(lp, 3, gl.FLOAT, false, 28, 0);
    gl.enableVertexAttribArray(lc);
    gl.vertexAttribPointer(lc, 4, gl.FLOAT, false, 28, 12);
    gl.bindVertexArray(null);
  }

  /** Which stars are lit (1) and which dim (0); null lights them all. */
  setLit(lit: Float32Array | null): void {
    const gl = this.gl;
    this.focus = lit !== null;
    gl.bindBuffer(gl.ARRAY_BUFFER, this.litBuf);
    gl.bufferData(gl.ARRAY_BUFFER, lit ?? new Float32Array(this.n), gl.DYNAMIC_DRAW);
  }

  /** Which points are shown at all (1) and which hidden (0). */
  setVisible(vis: Float32Array): void {
    const gl = this.gl;
    gl.bindBuffer(gl.ARRAY_BUFFER, this.visBuf);
    gl.bufferData(gl.ARRAY_BUFFER, vis, gl.DYNAMIC_DRAW);
  }

  /** Up to 12 spark positions, head first; an empty array hides them. */
  setSparks(pos: Float32Array): void {
    const gl = this.gl;
    this.sparkCount = Math.min(12, pos.length / 3);
    if (!this.sparkCount) return;
    gl.bindBuffer(gl.ARRAY_BUFFER, this.sparkPos);
    gl.bufferSubData(gl.ARRAY_BUFFER, 0, pos.subarray(0, this.sparkCount * 3));
  }

  /** Lines as x0 y0 z0 r g b a x1 y1 z1 r g b a per line. */
  setLines(data: Float32Array): void {
    const gl = this.gl;
    gl.bindBuffer(gl.ARRAY_BUFFER, this.lineBuf);
    gl.bufferData(gl.ARRAY_BUFFER, data, gl.DYNAMIC_DRAW);
    this.lineCount = data.length / 7;
  }

  draw(m: Float32Array, dpr: number): void {
    const gl = this.gl;
    gl.viewport(0, 0, this.canvas.width, this.canvas.height);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT);
    gl.enable(gl.BLEND);
    gl.blendFunc(gl.ONE, gl.ONE);
    if (this.lineCount) {
      gl.useProgram(this.line);
      gl.uniformMatrix4fv(gl.getUniformLocation(this.line, 'u_mvp'), false, m);
      gl.bindVertexArray(this.lineVao);
      gl.drawArrays(gl.LINES, 0, this.lineCount);
    }
    gl.useProgram(this.star);
    gl.uniformMatrix4fv(gl.getUniformLocation(this.star, 'u_mvp'), false, m);
    gl.uniform1f(gl.getUniformLocation(this.star, 'u_scale'), dpr * Math.min(1.4, Math.max(0.7, this.canvas.height / (900 * dpr))));
    gl.uniform1f(gl.getUniformLocation(this.star, 'u_focus'), this.focus ? 1 : 0);
    gl.bindVertexArray(this.starVao);
    gl.drawArrays(gl.POINTS, 0, this.n);
    if (this.sparkCount) {
      gl.uniform1f(gl.getUniformLocation(this.star, 'u_focus'), 1);
      gl.bindVertexArray(this.sparkVao);
      gl.drawArrays(gl.POINTS, 0, this.sparkCount);
    }
    gl.bindVertexArray(null);
  }
}
