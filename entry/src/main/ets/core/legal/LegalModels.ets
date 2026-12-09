export interface LegalLink { label: string; href: string; }
export interface LegalSection { id: string; title: string; paragraphs: string[]; bullets?: string[]; links?: LegalLink[]; }
export interface LegalDocument {
  id: string;
  title: string;
  summary: string;
  revision: string;
  consentVersion: string;
  effectiveDate: string;
  updatedAt: string;
  requiresAcceptance: boolean;
  sections: LegalSection[];
}
export interface LegalCatalog {
  schemaVersion: number;
  bundleVersion: string;
  locale: string;
  contact: string;
  provider: string;
  documents: LegalDocument[];
}
export interface LegalAcceptance {
  version: number;
  acceptedAt: string;
  locale: string;
  contentHash: string;
  documentVersions: string[];
}
