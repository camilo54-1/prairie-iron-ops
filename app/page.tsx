import Link from "next/link";

export default function Home() {
  return (
    <main className="mx-auto flex w-full max-w-2xl flex-1 flex-col gap-6 px-6 py-16">
      <h1 className="text-3xl font-semibold">Prairie Iron Ops</h1>
      <p className="text-lg">
        Warranty claims and inventory for Prairie Iron&apos;s Calgary and Toronto warehouses.
      </p>
      <ul className="list-disc space-y-1 pl-6">
        <li>
          Customers:{" "}
          <Link href="/claim" className="underline">
            make a warranty claim
          </Link>
          .
        </li>
        <li>Staff: sign-in and the dashboard are coming soon.</li>
      </ul>
      <p className="text-sm opacity-70">
        A learning project. Prairie Iron is fictional and all data is fake.
      </p>
    </main>
  );
}
