import { ReaderMode } from '../../core/library/ReaderMode';
import { ReaderMotion } from '../../core/theme/Tokens';

export class ReaderPageMotion {
  static drag(delta: number, width: number, hasNeighbour: boolean): number {
    if (hasNeighbour) { return Math.max(-width, Math.min(width, delta)); }
    const limit = width * ReaderMotion.rubberFraction;
    return Math.sign(delta) * limit * (1 - Math.exp(-Math.abs(delta) / (limit * ReaderMotion.rubberResistance)));
  }

  static commits(delta: number, velocity: number, width: number, hasNeighbour: boolean): boolean {
    if (!hasNeighbour || width <= 0 || delta === 0) { return false; }
    const direction = Math.sign(delta);
    const speed = velocity * direction;
    return speed >= ReaderMotion.flingVelocity ||
      (speed > -ReaderMotion.flingVelocity && Math.abs(delta) >= width * ReaderMotion.commitFraction);
  }

  static current(mode: ReaderMode, delta: number, hasPrevious: boolean): number {
    return mode === ReaderMode.Cover && delta > 0 && hasPrevious ? 0 : delta;
  }

  static previous(mode: ReaderMode, delta: number, width: number): number {
    return -width + delta;
  }

  static next(mode: ReaderMode, delta: number, width: number): number {
    return mode === ReaderMode.Cover ? 0 : width + delta;
  }
}
