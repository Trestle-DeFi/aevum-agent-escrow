import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Aevum Agent Escrow — Demo",
  description:
    "Conditional agent-to-agent escrow on QDay Aevum testnet: gasless EIP-3009 funding, ERC-8004 payee gate, spend caps and revocation.",
};

export default function RootLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
