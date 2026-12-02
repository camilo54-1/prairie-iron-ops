import { render, screen } from "@testing-library/react";
import { describe, expect, it } from "vitest";
import Home from "@/app/page";

describe("home page", () => {
  it("shows the app name and says the data is fake", () => {
    render(<Home />);
    expect(screen.getByRole("heading", { level: 1, name: "Prairie Iron Ops" })).toBeDefined();
    expect(screen.getByText(/all data is fake/i)).toBeDefined();
  });
});
