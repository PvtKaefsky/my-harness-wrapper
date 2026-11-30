const fs = require("node:fs");
for (const file of process.argv.slice(2)) {
  console.log(`${fs.readFileSync(file, "utf8").split("\n").length} ${file}`);
}
