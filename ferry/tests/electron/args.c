/* What an Electron app started by Ferry sees in its arguments: Ferry's own
 * switches for running without the Mac app sandbox and drawing in software
 * come after the app's own arguments (and before a "--" that ends them), so
 * a parser doesn't take the app's first argument for a switch's value
 * (freemac 1.324, LosslessCut). Original freemac code. */
#include <stdio.h>

int main(int argc, char **argv)
{
    for (int i = 1; i < argc; i++)
        printf("%d: %s\n", i, argv[i]);
    return 0;
}
