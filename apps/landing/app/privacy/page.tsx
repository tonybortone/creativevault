import { LegalPage, legalMetadata } from "@/components/legal/legal-page";
import { PRIVACY } from "@/lib/legal";

export const metadata = legalMetadata(PRIVACY, "/privacy");

export default function Privacy() {
  return <LegalPage doc={PRIVACY} />;
}
