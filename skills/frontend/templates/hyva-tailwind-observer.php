<?php

declare(strict_types=1);

namespace {Vendor}\{Module}\Observer;

use Magento\Framework\Component\ComponentRegistrar;
use Magento\Framework\Component\ComponentRegistrarInterface;
use Magento\Framework\Event\Observer;
use Magento\Framework\Event\ObserverInterface;

/**
 * Adds this module to app/etc/hyva-themes.json, so that the Tailwind build scans its templates.
 */
class RegisterModuleForHyvaConfig implements ObserverInterface
{
    /**
     * @param \Magento\Framework\Component\ComponentRegistrarInterface $componentRegistrar
     */
    public function __construct(
        private readonly ComponentRegistrarInterface $componentRegistrar
    ) {
    }

    /**
     * Append the module path, relative to the Magento root.
     *
     * @param \Magento\Framework\Event\Observer $observer
     * @return void
     */
    public function execute(Observer $observer): void
    {
        $path = (string) $this->componentRegistrar->getPath(ComponentRegistrar::MODULE, '{Vendor}_{Module}');
        $root = BP . '/';
        if (!str_starts_with($path, $root)) {
            return;
        }

        $config = $observer->getData('config');
        $extensions = $config->getData('extensions') ?? [];
        $extensions[] = ['src' => substr($path, strlen($root))];
        $config->setData('extensions', $extensions);
    }
}
