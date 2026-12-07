import { buildApp, createServices } from './app.js';
import { loadConfig } from './config.js';

async function main(): Promise<void> {
  const config = loadConfig();
  const services = createServices({ config });
  const app = await buildApp(services);

  await app.listen({ host: config.host, port: config.port });
  app.log.info(
    `Lyrify media API listening on http://${config.host}:${config.port}`,
  );
}

main().catch((error) => {
  console.error(error);
  process.exit(1);
});
