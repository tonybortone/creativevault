import { LegalPage, legalMetadata } from "@/components/legal/legal-page";
import { TERMS } from "@/lib/legal";

export const metadata = legalMetadata(TERMS, "/terms");

export default function Terms() {
  return <LegalPage doc={TERMS} />;
}
