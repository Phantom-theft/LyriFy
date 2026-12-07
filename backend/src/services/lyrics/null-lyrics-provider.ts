import type { LyricsDocument } from '../../models/lyrics.js';
import type {
  LyricsLookupRequest,
  LyricsProvider,
} from './lyrics-provider.js';

/** Default M4.1 provider — always returns no lyrics. */
export class NullLyricsProvider implements LyricsProvider {
  readonly name = 'null';

  async lookup(_request: LyricsLookupRequest): Promise<LyricsDocument | null> {
    return null;
  }
}
