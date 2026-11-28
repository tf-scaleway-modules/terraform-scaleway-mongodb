// Smoke test of a MongoDB endpoint, run as: mongosh --nodb --file ping.js
// Host (the SRV name of the endpoint), user, password and CA file come from the environment, never from
// the command line, so no credential appears in argv or in a connection string
// passed to mongosh.
const env = process.env;
for (const key of ['MONGO_HOST', 'MONGO_USER', 'MONGO_PASSWORD', 'MONGO_CA_FILE']) {
  if (!env[key]) {
    throw new Error(key + ' is not set');
  }
}
const enc = encodeURIComponent;
// The endpoint name has SRV and TXT records only (mongodb+srv). The instance
// certificate is self-signed without subject alternative name: the chain is
// verified against it (tlsCAFile), the host name cannot be.
const uri = 'mongodb+srv://' + enc(env.MONGO_USER) + ':' + enc(env.MONGO_PASSWORD) + '@' +
  env.MONGO_HOST + '/admin?authSource=admin&tls=true&tlsAllowInvalidHostnames=true&tlsCAFile=' +
  enc(env.MONGO_CA_FILE) + '&serverSelectionTimeoutMS=30000';
const conn = new Mongo(uri);
if (conn.getDB('admin').runCommand({ ping: 1 }).ok !== 1) {
  throw new Error('ping failed');
}
// An optional write proves the roles of the user: MONGO_WRITE_DB names a database.
if (env.MONGO_WRITE_DB) {
  const coll = conn.getDB(env.MONGO_WRITE_DB).getCollection('smoke');
  coll.insertOne({ run: env.MONGO_RUN || 'it' });
  if (coll.countDocuments({}) < 1) {
    throw new Error('written document not found');
  }
}
print('ping ok');
