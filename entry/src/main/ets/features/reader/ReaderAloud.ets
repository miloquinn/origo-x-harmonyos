import { textToSpeech } from '@kit.CoreSpeechKit';
import { TextDocument } from '../../core/library/TextDocument';
import { AloudText } from '../../core/library/AloudText';

/** Offline system voices exposed by CoreSpeechKit on this platform. */
export enum AloudVoice {
  female = 13,
  male = 21
}

export class AloudOptions {
  readonly voice: AloudVoice;
  /** Speaking rate multiplier understood by the engine's extraParams. */
  readonly speed: number;
  constructor(voice: AloudVoice = AloudVoice.female, speed: number = 1) {
    this.voice = voice;
    this.speed = speed;
  }
  withSpeed(speed: number): AloudOptions {
    return new AloudOptions(this.voice, Math.min(3, Math.max(0.5, speed)));
  }
  withVoice(voice: AloudVoice): AloudOptions {
    return new AloudOptions(voice, this.speed);
  }
}

/**
 * Foreground system TTS.
 *
 * Design points that matter for correctness:
 * - One engine instance, created lazily and reused; CoreSpeechKit allows few instances.
 * - Every utterance carries a revision-scoped request id, so callbacks from a stopped or
 *   replaced request can never advance the reader (stale-completion guard).
 * - Text is normalized for speech first: decorative marks are silent, ellipses become
 *   pauses. Otherwise the engine reads out typography instead of prose.
 * - Progress is reported per paragraph so the page follows along, and the callback is the
 *   only place that advances, which keeps pause/seek from racing the engine.
 */
@ObservedV2
export class ReaderAloud {
  @Trace visible: boolean = false;
  @Trace playing: boolean = false;
  @Trace starting: boolean = false;
  @Trace error: string = '';
  @Trace options: AloudOptions = new AloudOptions();
  /** Chapter-relative paragraph index currently being spoken. */
  @Trace paragraphIndex: number = 0;

  private engine: textToSpeech.TextToSpeechEngine | undefined = undefined;
  private engineVoice: AloudVoice = AloudVoice.female;
  private revision: number = 0;
  private requestId: string = '';
  private document: TextDocument | undefined = undefined;
  private index: number = 0;
  private startOffset: number = 0;
  private onSeek: (offset: number) => void = () => {};

  get supported(): boolean { return true; }

  async play(document: TextDocument, offset: number, onSeek: (offset: number) => void): Promise<void> {
    this.pause();
    this.visible = true; this.starting = true; this.error = '';
    const revision = ++this.revision;
    this.document = document;
    this.index = Math.max(0, document.paragraphAt(offset));
    this.startOffset = Math.max(0, offset);
    this.paragraphIndex = this.index;
    this.onSeek = onSeek;
    try {
      await this.ensureEngine(revision);
      if (revision !== this.revision) { return; }
      this.playing = true;
      this.speak();
    } catch (_) {
      if (revision === this.revision) {
        this.playing = false;
        this.error = '朗读暂不可用，请检查系统语音设置后重试';
      }
    } finally {
      if (revision === this.revision) { this.starting = false; }
    }
  }

  /** Creates the engine once, then reuses it. Voice changes rebuild the engine. */
  private async ensureEngine(revision: number): Promise<void> {
    if (this.engine && this.engineVoice === this.options.voice) { return; }
    this.shutdownEngine();
    const engine = await textToSpeech.createEngine({
      language: 'zh-CN',
      person: this.options.voice,
      online: 1
    });
    if (revision !== this.revision) { engine.shutdown(); return; }
    this.engine = engine;
    this.engineVoice = this.options.voice;
    const listener: textToSpeech.SpeakListener = {
      onStart: (_id: string, _response: textToSpeech.StartResponse): void => {},
      onComplete: (id: string, response: textToSpeech.CompleteResponse): void => {
        // type 1 = utterance finished; anything else is a partial/segment boundary.
        if (id !== this.requestId || response.type !== 1 || !this.playing) { return; }
        this.advance();
      },
      onStop: (_id: string, _response: textToSpeech.StopResponse): void => {},
      onError: (id: string, _code: number, _message: string): void => {
        if (id !== this.requestId) { return; }
        this.playing = false;
        this.error = '朗读暂不可用，请检查系统语音设置后重试';
      }
    };
    engine.setListener(listener);
  }

  private shutdownEngine(): void {
    try { this.engine?.shutdown(); } catch (_) { /* Shutdown stays idempotent. */ }
    this.engine = undefined;
  }

  /** Moves to the next speakable paragraph; stops cleanly at the end of the document. */
  private advance(): void {
    const document = this.document;
    if (!document) { this.playing = false; return; }
    this.index++;
    this.startOffset = 0;
    // Skip images and paragraphs that are only punctuation.
    while (this.index < document.paragraphs.length) {
      const paragraph = document.paragraphs[this.index];
      if (!paragraph.image && !AloudText.from(paragraph.text).empty) { break; }
      this.index++;
    }
    if (this.index >= document.paragraphs.length) {
      this.playing = false;
      this.paragraphIndex = Math.max(0, document.paragraphs.length - 1);
      return;
    }
    this.paragraphIndex = this.index;
    this.speak();
  }

  private speak(): void {
    const document = this.document;
    const engine = this.engine;
    if (!document || !engine || !this.playing) { return; }
    const paragraph = document.paragraphs[this.index];
    if (!paragraph) { this.playing = false; return; }

    // Speak from the resume offset inside this paragraph, then normalize for speech.
    const within = Math.max(0, Math.min(paragraph.text.length, this.startOffset - paragraph.offset));
    const speech = AloudText.from(paragraph.text.slice(within));
    const baseOffset = paragraph.offset + within + speech.leadingOffset;
    if (speech.empty) { this.advance(); return; }

    this.requestId = `Origo${this.revision}P${this.index}`;
    this.onSeek(baseOffset);
    try {
      const params: textToSpeech.SpeakParams = { requestId: this.requestId };
      if (this.options.speed !== 1) {
        // CoreSpeechKit takes rate/volume/pitch through extraParams; undocumented keys are
        // ignored by the engine rather than rejected, so this stays safe on older builds.
        params.extraParams = { 'speed': this.options.speed };
      }
      engine.speak(speech.text, params);
    } catch (_) {
      this.playing = false;
      this.error = '无法开始朗读，请重试';
    }
  }

  /** Applies a new rate; takes effect on the next paragraph to avoid mid-sentence jumps. */
  setSpeed(speed: number): void {
    this.options = this.options.withSpeed(speed);
  }

  /** Switching voice rebuilds the engine, so stop first and let the caller resume. */
  async setVoice(voice: AloudVoice): Promise<void> {
    if (this.options.voice === voice) { return; }
    const wasPlaying = this.playing;
    const document = this.document;
    const seek = this.onSeek;
    const resumeOffset = this.startOffset;
    this.pause();
    this.options = this.options.withVoice(voice);
    this.shutdownEngine();
    if (wasPlaying && document) { await this.play(document, resumeOffset, seek); }
  }

  pause(): void {
    this.revision++;
    this.requestId = '';
    this.playing = false;
    this.starting = false;
    try { this.engine?.stop(); } catch (_) { /* The engine may already be stopped. */ }
  }

  /** Stops and hides the panel; the engine is kept for the next session. */
  stop(): void {
    this.pause();
    this.visible = false;
    this.error = '';
  }

  dispose(): void {
    this.stop();
    this.shutdownEngine();
    this.document = undefined;
    this.onSeek = () => {};
  }
}
