{dummySecretFile, ...}: {
  nps.stacks.moneymatter = {
    enable = true;
    jwtSecretFile = dummySecretFile;
    sessionIdSecretFile = dummySecretFile;
    betterAuthSecretFile = dummySecretFile;
    db.passwordFile = dummySecretFile;
  };
}
