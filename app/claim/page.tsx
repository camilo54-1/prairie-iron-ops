import type { Metadata } from "next";
import ClaimForm from "./ClaimForm";

export const metadata: Metadata = {
  title: "Make a warranty claim | Prairie Iron",
};

export default function ClaimPage() {
  return (
    <main className="mx-auto flex w-full max-w-2xl flex-1 flex-col gap-6 px-6 py-12">
      <div className="space-y-2">
        <h1 className="text-3xl font-semibold">Make a warranty claim</h1>
        <p>
          Start with your order number and the email address you ordered with. We&apos;ll show the
          products on that order.
        </p>
      </div>
      <ClaimForm />
    </main>
  );
}
