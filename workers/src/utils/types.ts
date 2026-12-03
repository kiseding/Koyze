/** Shared type definitions for koyze-api */

export interface SongInfo {
  name: string;
  singer: string;
  source: string;
  songmid: string;
  albumName?: string;
  albumId?: string;
  img?: string;
  interval?: string;
  types?: string[];
  hash?: string;
  mrcUrl?: string;
  lrcUrl?: string;
  trcUrl?: string;
}
