// A real popup DOM handler; the native test drives it without showing desktop UI.
const incrementButton = document.createElement('button');
incrementButton.id = 'regression-increment';
incrementButton.textContent = 'Increment stored count';
incrementButton.addEventListener('click', async () => {
  const previous = await browser.storage.local.get('popupClickCount');
  const count = (previous.popupClickCount || 0) + 1;
  await browser.storage.local.set({popupClickCount: count});
  const observed = await browser.runtime.sendMessage('regression-click-count');
  document.documentElement.dataset.popupClickCount = String(observed);
});
document.body.append(incrementButton);
// A page that records a tab through chrome.tabCapture; the native test drives it.
globalThis.captureRegression = {
  statuses: [],
  async start(limits = {}, audio = false, video = true) {
    const id = await chrome.runtime.sendMessage('regression-tabcapture-id');
    if (!id.value) return id;
    this.id = id.value;
    return this.open(limits, audio, video);
  },
  async open(limits = {}, audio = false, video = true) {
    const source = wanted => wanted && {mandatory: {chromeMediaSource: 'tab', chromeMediaSourceId: this.id, ...wanted}};
    try { this.stream = await navigator.mediaDevices.getUserMedia({video: source(video && limits), audio: source(audio && {})}); }
    catch (error) { return {failure: `${error.name}: ${error.message}`}; }
    this.ended = false;
    for (const track of this.stream.getTracks()) track.addEventListener('ended', () => { this.ended = true; });
    return {tracks: this.stream.getTracks().map(track => `${track.kind}:${track.readyState}`).sort().join()};
  },
  // The seconds by which the Mac's audio clock, on which a track plays, is
  // ahead of this page's ordinary clock. The first call starts a clock to
  // read, and there is no answer until that runs.
  ahead() {
    if (!this.clock) (this.clock = new AudioContext()).resume();
    const stamp = this.clock.getOutputTimestamp();
    return stamp.contextTime ? stamp.contextTime - stamp.performanceTime / 1000 : null;
  },
  // What the audio track carries on each side: how loud that side's own tone
  // and the other side's are, and how often the wave jumps. A steady tone obeys
  // x[n+1] = 2cos(w)x[n] - x[n-1] at every sample, and a lost, doubled or
  // misplaced stretch of sound breaks that where it happens.
  async listen(tones) {
    if (this.ear?.stream !== this.stream) {
      await this.ear?.context.close();
      const context = new AudioContext();
      await context.resume();
      const sides = context.createChannelSplitter(2);
      context.createMediaStreamSource(this.stream).connect(sides);
      // Each remembers the last two thirds of a second of its side.
      this.ear = {stream: this.stream, context, analysers: tones.map((tone, side) => {
        const analyser = context.createAnalyser();
        analyser.fftSize = 32768;
        sides.connect(analyser, side);
        return analyser;
      })};
      await new Promise(resolve => setTimeout(resolve, 900));
    }
    const context = this.ear.context;
    return {rate: context.sampleRate, state: context.state, sides: this.ear.analysers.map((analyser, side) => {
      const wave = new Float32Array(analyser.fftSize);
      analyser.getFloatTimeDomainData(wave);
      const turn = hertz => 2 * Math.cos(2 * Math.PI * hertz / context.sampleRate);
      const level = hertz => {
        let last = 0, before = 0;
        for (const sample of wave) [last, before] = [sample + turn(hertz) * last - before, last];
        return 2 * Math.sqrt(last * last + before * before - turn(hertz) * last * before) / wave.length;
      };
      const own = level(tones[side]);
      let jumps = 0, jumped = -9;
      for (let index = 1; index + 1 < wave.length; index++) {
        if (Math.abs(wave[index + 1] - turn(tones[side]) * wave[index] + wave[index - 1]) < Math.max(own, 1e-4) / 100) continue;
        if (index - jumped > 2) jumps++;
        jumped = index;
      }
      return {own, other: level(tones[1 - side]), jumps};
    })};
  },
  // For how long the left side has stayed below a level, and when that was read.
  quiet(level) {
    const wave = new Float32Array(this.ear.analysers[0].fftSize);
    this.ear.analysers[0].getFloatTimeDomainData(wave);
    let index = wave.length;
    while (index && Math.abs(wave[index - 1]) < level) index--;
    return {seconds: (wave.length - index) / this.ear.context.sampleRate, at: Date.now()};
  },
  // The middle of the frame the track carries now. A video element shows the
  // first frame it is given whether or not it may play, and WebKit lets a
  // page that nobody clicked play nothing while the Mac is in Low Power Mode.
  async look() {
    const track = this.stream.getVideoTracks()[0];
    const seen = {ended: this.ended, state: track.readyState, statuses: this.statuses.join()};
    if (track.readyState === 'ended') return seen;
    const video = document.createElement('video');
    Object.assign(video, {srcObject: this.stream, muted: true, playsInline: true});
    video.style.cssText = 'position:fixed;width:1px;height:1px;opacity:0;left:-10px;top:-10px';
    document.body.append(video);
    await Promise.race([new Promise(resolve => video.addEventListener('loadeddata', resolve, {once: true})), new Promise(resolve => setTimeout(resolve, 2000))]);
    const context = document.createElement('canvas').getContext('2d', {willReadFrequently: true});
    context.drawImage(video, 0, 0, 32, 32);
    const [red, green, blue] = context.getImageData(16, 16, 1, 1).data;
    Object.assign(seen, {red, green, blue, width: video.videoWidth, height: video.videoHeight});
    video.remove();
    return seen;
  },
  // The file a MediaRecorder makes of the stream, which is what an extension
  // that records a tab keeps: how long its sound is and how loud, and how
  // large its picture.
  async record(seconds) {
    const recorder = new MediaRecorder(this.stream), parts = [];
    recorder.addEventListener('dataavailable', event => parts.push(event.data));
    const stopped = new Promise(resolve => recorder.addEventListener('stop', resolve, {once: true}));
    recorder.start();
    await new Promise(resolve => setTimeout(resolve, seconds * 1000));
    recorder.stop();
    await stopped;
    const file = new Blob(parts, {type: recorder.mimeType}), made = {type: file.type, size: file.size};
    const context = new AudioContext();
    try {
      const sound = await context.decodeAudioData(await file.arrayBuffer());
      const loud = side => Math.SQRT2 * Math.sqrt(sound.getChannelData(side).reduce((sum, sample) => sum + sample * sample, 0) / sound.length);
      Object.assign(made, {seconds: sound.duration, sides: Array.from({length: sound.numberOfChannels}, (unused, side) => loud(side))});
    } catch (error) { made.failure = String(error); }
    await context.close();
    const video = document.createElement('video');
    await new Promise(resolve => {
      for (const event of ['loadedmetadata', 'error']) video.addEventListener(event, resolve, {once: true});
      setTimeout(resolve, 3000);
      video.src = URL.createObjectURL(file);
    });
    return Object.assign(made, {width: video.videoWidth, height: video.videoHeight});
  },
  stop() {
    for (const track of this.stream.getTracks()) track.stop();
    return true;
  },
};
chrome.tabCapture?.onStatusChanged.addListener(info => captureRegression.statuses.push(info.status));
