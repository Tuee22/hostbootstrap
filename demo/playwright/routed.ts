import { test as base } from "@playwright/test";

// The only way to declare a routed case. A case is titled "journey:<name> variant:<name>", and every
// request it makes, from the page, the context or the request client, carries the header
// x-routed-token: <ROUTED_RUN>.<project>.<journey>.<variant>. The service journals that token with
// each request it receives, so the contract can match the service's own record to the case without
// trusting anything the client reports.
//
// A case also reports one terminal observation: the run, the deployment the service named in its
// x-routed-deployment header, and the assertions the case executed. The fixture prints it as a single
// "routed-seen" line when the case ends, so it exists even for a case that failed part way.

type Headed = { headers(): { [name: string]: string } };

export type Routed = {
  saw(response: Headed): void;
  passed(assertion: string): void;
};

const titlePattern = /^journey:([a-z0-9-]+) variant:([a-z0-9-]+)$/;

function tokenOf(project: string, title: string): string {
  const match = titlePattern.exec(title);
  if (match === null) {
    throw new Error(`not a routed case title: ${title}`);
  }
  return [process.env.ROUTED_RUN ?? "", project, match[1], match[2]].join(".");
}

export const test = base.extend<{ routed: Routed }>({
  extraHTTPHeaders: async ({}, use, testInfo) => {
    await use({ "x-routed-token": tokenOf(testInfo.project.name, testInfo.title) });
  },
  routed: async ({}, use) => {
    let deployment = "";
    const assertions: string[] = [];
    await use({
      saw(response) {
        const named = response.headers()["x-routed-deployment"] ?? "";
        if (named === "") {
          throw new Error("the response names no deployment");
        }
        deployment = named;
      },
      passed(assertion) {
        assertions.push(assertion);
      },
    });
    console.log("routed-seen " + JSON.stringify({ run: process.env.ROUTED_RUN ?? "", deployment, assertions }));
  },
});

export function routedTest(journey: string, variant: string, body: Parameters<typeof test>[1]): void {
  test(`journey:${journey} variant:${variant}`, body);
}
