// Small helpers so every claim route answers in the same shape: { error, fields? }.

import { NextResponse } from "next/server";
import { z } from "zod";
import type { ClaimError } from "@/lib/claims/errors";

export function errorResponse({ status, error }: ClaimError, fields?: Record<string, string[]>) {
  return NextResponse.json(fields ? { error, fields } : { error }, { status });
}

/** 400 with a message per field, for format problems (these reveal nothing about orders). */
export function validationResponse(zodError: z.ZodError) {
  const { fieldErrors } = z.flattenError(zodError);
  return errorResponse(
    { status: 400, error: "Please fix the highlighted fields." },
    fieldErrors as Record<string, string[]>,
  );
}

/** Logs a server-side failure without any customer data (no emails, descriptions or photos). */
export function logFailure(where: string, error: { code?: string; hint?: string | null } | null | undefined) {
  console.error(`[claims] ${where} failed`, { code: error?.code ?? null, hint: error?.hint ?? null });
}
