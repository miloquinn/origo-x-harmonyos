import { hvigor } from '@ohos/hvigor';
import { appTasks, OhosAppContext, OhosPluginId } from '@ohos/hvigor-ohos-plugin';
import { existsSync, readFileSync } from 'fs';
import { homedir } from 'os';
import { join } from 'path';

// Local debug signing stays outside Git, including certificate paths and passwords.
hvigor.nodesEvaluated(() => {
    const signingFile = process.env.ORIGO_HARMONY_SIGNING_FILE ||
        join(homedir(), '.ohos', 'config', 'origo-x-debug-signing.json');
    if (!existsSync(signingFile)) { return; }
    const context = hvigor.getRootNode().getContext(OhosPluginId.OHOS_APP_PLUGIN) as OhosAppContext;
    const profile = context.getBuildProfileOpt();
    profile.app.signingConfigs = JSON.parse(readFileSync(signingFile, 'utf8'));
    context.setBuildProfileOpt(profile);
});

export default {
    system: appTasks,  /* Built-in plugin of Hvigor. It cannot be modified. */
    plugins:[]         /* Custom plugin to extend the functionality of Hvigor. */
}
