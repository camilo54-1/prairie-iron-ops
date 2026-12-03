import type { Metadata } from "next";
import "./globals.css";
import ClaimsClosedBanner from "./ClaimsClosedBanner";

export const metadata: Metadata = {
  title: "Prairie Iron Ops",
  description:
    "Warranty claims and inventory for Prairie Iron (a fictional company; all data is fake).",
};

export default function RootLayout({ children }: LayoutProps<"/">) {
  return (
    <html lang="en" className="h-full antialiased">
      <body className="flex min-h-full flex-col">
        <ClaimsClosedBanner />
        {children}
      </body>
    </html>
  );
}
